import CoreGraphics
import Foundation
import IOKit

typealias DID = CGDirectDisplayID
struct Problem: LocalizedError {
  let message: String
  init(_ message: String) { self.message = message }
  var errorDescription: String? { message }
}
enum Mode: Int, CaseIterable {
  case laptop = 1
  case mirror, extend, external
  static func enabled(paired: Bool, lidOpen: Bool, canDisconnect: Bool, current: Mode?) -> Set<Mode>
  {
    guard paired && lidOpen else { return [] }
    if canDisconnect { return Set(allCases) }
    return current == .mirror || current == .extend ? [.mirror, .extend] : []
  }
  var title: String { ["MacBook only", "Mirror", "Extend", "External only"][rawValue - 1] }
  var symbol: String {
    ["laptopcomputer", "rectangle.on.rectangle", "display.2", "display"][rawValue - 1]
  }
}
private enum Driver {
  // Private WindowServer hooks. They are optional and used for single-display operation.
  typealias List =
    @convention(c) (UInt32, UnsafeMutablePointer<DID>?, UnsafeMutablePointer<UInt32>?) -> CGError
  typealias Enable = @convention(c) (CGDisplayConfigRef?, DID, Bool) -> CGError
  static let handle = dlopen(
    "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY | RTLD_LOCAL)
  static let list: List? = handle.flatMap { dlsym($0, "CGSGetDisplayList") }.map {
    unsafeBitCast($0, to: List.self)
  }
  static let enable: Enable? = handle.flatMap { dlsym($0, "CGSConfigureDisplayEnabled") }.map {
    unsafeBitCast($0, to: Enable.self)
  }
}
func openLid() -> Bool {
  let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
  guard root != 0 else { return false }
  defer { IOObjectRelease(root) }
  let value =
    IORegistryEntryCreateCFProperty(
      root, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool
  return value == false
}
func online(_ id: DID) -> Bool { CGDisplayIsOnline(id) != 0 }
func builtin(_ id: DID) -> Bool { CGDisplayIsBuiltin(id) != 0 }
func active(_ id: DID) -> Bool { online(id) && CGDisplayIsActive(id) != 0 }
func mirrored(_ id: DID) -> Bool {
  CGDisplayIsInMirrorSet(id) != 0 || CGDisplayMirrorsDisplay(id) != 0
}
func key(_ id: DID) -> String {
  "\(builtin(id))-\(CGDisplayVendorNumber(id))-\(CGDisplayModelNumber(id))-\(CGDisplaySerialNumber(id))"
}
struct Layout {
  let ids: [DID]
  init() {
    var buf = [DID](repeating: 0, count: 32)
    var n: UInt32 = 0
    if Driver.list?(32, &buf, &n) != .success {
      if CGGetOnlineDisplayList(32, &buf, &n) != .success { n = 0 }
    }
    ids = buf.prefix(Int(n)).filter {
      $0 != 0
        && (online($0) || builtin($0) || CGDisplayVendorNumber($0) != 0
          || CGDisplayModelNumber($0) != 0)
    }
  }
  var live: [DID] { ids.filter(online) }
  var internalID: DID? { ids.first(where: builtin) }
  var others: [DID] { ids.filter { !builtin($0) } }
  var mode: Mode? {
    guard let laptop = internalID else { return nil }
    if live.count == 1 && active(live[0]) { return live[0] == laptop ? .laptop : .external }
    guard live.count == 2, online(laptop) else { return nil }
    if live.contains(where: mirrored) { return .mirror }
    return live.allSatisfy(active) ? .extend : nil
  }
  var description: String {
    let info = ids.map { id -> String in
      let name = builtin(id) ? "MacBook" : "External"
      guard online(id), let m = CGDisplayCopyDisplayMode(id) else {
        return "\(name) #\(id) offline"
      }
      let origin = CGDisplayBounds(id).origin
      return
        "\(name) #\(id) \(m.width)x\(m.height) pixels=\(m.pixelWidth)x\(m.pixelHeight) mode=\(m.ioDisplayModeID) hz=\(m.refreshRate) at=\(Int(origin.x)),\(Int(origin.y)) mirrorOf=\(CGDisplayMirrorsDisplay(id)) main=\(CGDisplayIsMain(id))"
    }
    return ([mode?.title ?? "Other"] + info).joined(separator: " | ")
  }
}
private struct PanelState {
  let identity: String, origin: CGPoint, mode: CGDisplayMode
  init?(_ id: DID) {
    guard let m = CGDisplayCopyDisplayMode(id) else { return nil }
    identity = key(id)
    origin = CGDisplayBounds(id).origin
    mode = m
  }
}
final class Switcher {
  private var saved: [PanelState] = []
  var singleSupported: Bool { Driver.list != nil && Driver.enable != nil }
  var changed = false
  func remember() {
    let s = Layout()
    if s.mode == .extend && s.others.count == 1 {
      saved = s.live.compactMap(PanelState.init)
    }
  }
  private func transaction(_ operation: (CGDisplayConfigRef) throws -> Void) throws {
    var c: CGDisplayConfigRef?
    guard CGBeginDisplayConfiguration(&c) == .success, let config = c else {
      throw Problem("macOS is busy. Try again in a moment.")
    }
    do { try operation(config) } catch {
      CGCancelDisplayConfiguration(config)
      throw error
    }
    let status = CGCompleteDisplayConfiguration(config, .forAppOnly)
    guard status == .success else {
      throw Problem("macOS declined the display change (\(status.rawValue)).")
    }
    changed = true
  }
  private func check(_ result: CGError) throws {
    if result != .success {
      throw Problem("The display did not accept the change (\(result.rawValue)).")
    }
  }
  private func wait(_ message: String, _ ready: () -> Bool) throws {
    for _ in 0..<40 {
      if ready() { return }
      Thread.sleep(forTimeInterval: 0.075)
    }
    throw Problem(message)
  }
  private func toggle(_ id: DID, on: Bool) throws {
    guard let set = Driver.enable, Driver.list != nil else {
      throw Problem("This macOS version does not expose single-screen control.")
    }
    let now = Layout()
    guard now.ids.contains(id) else { throw Problem("Display connection changed. Try again.") }
    if online(id) == on { return }
    if !on {
      guard openLid(), now.mode == .extend, now.live.count == 2,
        now.live.contains(where: { $0 != id && active($0) && CGDisplayIsAsleep($0) == 0 })
      else {
        throw Problem("Keep both screens connected and awake with the lid open.")
      }
    }
    if on && builtin(id) && !openLid() { throw Problem("Open the MacBook lid first.") }
    try transaction { config in try check(set(config, id, on)) }
    try wait("The screen did not switch. Check its connection.") { online(id) == on }
  }
  private func unmirror() throws {
    let followers = Layout().live.filter { CGDisplayMirrorsDisplay($0) != 0 }
    if !followers.isEmpty {
      try transaction { cfg in
        for id in followers {
          try check(CGConfigureDisplayMirrorOfDisplay(cfg, id, kCGNullDirectDisplay))
        }
      }
      try wait("Could not stop mirroring.") { !Layout().live.contains(where: mirrored) }
    }
  }
  private func restoreLayout() throws {
    let now = Layout()
    guard now.mode == .extend, saved.count == 2,
      Set(now.live.map(key)) == Set(saved.map({ $0.identity }))
    else { return }
    let pairs = now.live.compactMap { id in
      saved.first(where: { $0.identity == key(id) }).map { (id, $0) }
    }
    let needsMode: (DID, PanelState) -> Bool = {
      CGDisplayCopyDisplayMode($0)?.ioDisplayModeID != $1.mode.ioDisplayModeID
    }
    if pairs.contains(where: {
      CGDisplayBounds($0.0).origin != $0.1.origin || needsMode($0.0, $0.1)
    }) {
      try transaction { cfg in
        for (id, old) in pairs {
          if needsMode(id, old) {
            try check(CGConfigureDisplayWithDisplayMode(cfg, id, old.mode, nil))
          }
          try check(CGConfigureDisplayOrigin(cfg, id, Int32(old.origin.x), Int32(old.origin.y)))
        }
      }
    }
  }
  // Recovery only enables displays and removes mirroring. Never disable a screen here.
  func recover() throws {
    var s = Layout()
    if let laptop = s.internalID, !online(laptop), openLid() { try toggle(laptop, on: true) }
    s = Layout()
    if s.others.count == 1, let id = s.others.first, !online(id) { try toggle(id, on: true) }
    if Layout().live.count == 2 && Layout().internalID.map(online) == true {
      try unmirror()
      try wait("Both screens could not be extended.") { Layout().mode == .extend }
      try restoreLayout()
    }
  }
  func apply(_ mode: Mode) throws {
    let before = Layout()
    if before.mode == mode { return }
    guard openLid() else { throw Problem("Open the MacBook lid first.") }
    guard before.internalID != nil, before.others.count == 1 else {
      throw Problem("Connect one external monitor to use this menu.")
    }
    remember()
    try recover()
    if mode == .extend {
      try wait("Check the external monitor and its cable.") { Layout().mode == .extend }
      return
    }
    let pair = Layout()
    guard pair.mode == .extend, let laptop = pair.internalID, let other = pair.others.first,
      pair.others.count == 1
    else { throw Problem("Both displays must be available.") }
    switch mode {
    case .mirror:
      try transaction { cfg in try check(CGConfigureDisplayMirrorOfDisplay(cfg, other, laptop)) }
    case .laptop: try toggle(other, on: false)
    case .external: try toggle(laptop, on: false)
    case .extend: break
    }
    try wait("macOS did not confirm the requested mode.") { Layout().mode == mode }
  }
}
