import ApplicationServices
import Cocoa

private func filterMedia(
  _ proxy: CGEventTapProxy, _ type: CGEventType, _ event: CGEvent,
  _ info: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
  guard let info else { return .passUnretained(event) }
  let driver = Unmanaged<KeyDriver>.fromOpaque(info).takeUnretainedValue()
  if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
    driver.recoverTap()
    return .passUnretained(event)
  }
  if type.rawValue == NSEvent.EventType.systemDefined.rawValue,
    let converted = NSEvent(cgEvent: event),
    driver.filter(converted)
  {
    return nil
  }
  return .passUnretained(event)
}

/// The event callback never waits on another app or the monitor. Window lookups
/// run in order, independent of each display's own serial brightness queue.
final class KeyDriver: NSObject {
  private let dashboard: Dashboard
  let hud = LightHUD()
  private var tap: CFMachPort?
  private var source: CFRunLoopSource?
  private var watcher: Timer?
  private var timer: Timer?
  private var hold = BrightnessHold()
  private var captured = Set<Int>()
  private var generation = 0
  private var pressID = 0
  private var heldKey: Int?
  private var pressedAt: TimeInterval = 0
  private let lookup = DispatchQueue(label: "app.lynxdisplay.focus", qos: .userInteractive)
  private let defaults: UserDefaults
  private(set) var follow: BrightnessFollow
  private var running = false
  private var awake = true
  var ready: Bool {
    if let tap { return CGEvent.tapIsEnabled(tap: tap) }
    return false
  }
  var blocked: () -> Bool = { false }
  init(_ dashboard: Dashboard, defaults: UserDefaults = .standard) {
    self.dashboard = dashboard
    self.defaults = defaults
    // Retain an already authorised 0.4 setup. New and unknown settings fail closed.
    let saved = defaults.string(forKey: "brightnessFollow")
    if saved == nil && defaults.bool(forKey: "offeredBrightnessAccess") && AXIsProcessTrusted() {
      follow = .active
      defaults.set(follow.rawValue, forKey: "brightnessFollow")
    } else {
      follow = BrightnessFollow(saved: saved)
    }
    super.init()
  }
  func start() {
    guard !running else { return }
    running = true
    let center = NSWorkspace.shared.notificationCenter
    for note in [
      NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
      NSWorkspace.sessionDidResignActiveNotification,
    ] {
      center.addObserver(self, selector: #selector(pause), name: note, object: nil)
    }
    for note in [
      NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
      NSWorkspace.sessionDidBecomeActiveNotification,
    ] {
      center.addObserver(self, selector: #selector(resume), name: note, object: nil)
    }
    reconcile()
  }
  @objc func askForAccess() {
    guard follow != .disabled else { return }
    if !AXIsProcessTrusted() {
      let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
      _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
    }
    reconcile()
  }
  @objc func pause() {
    awake = false
    reconcile()
  }
  @objc func resume() {
    awake = true
    reconcile()
  }
  func stop() {
    running = false
    NSWorkspace.shared.notificationCenter.removeObserver(self)
    reconcile()
  }
  func select(_ mode: BrightnessFollow) {
    cancel()
    follow = mode
    defaults.set(mode.rawValue, forKey: "brightnessFollow")
    reconcile()
    if running && !ready && mode != .disabled { askForAccess() }
  }
  func reconcile() {
    watcher?.invalidate()
    watcher = nil
    guard running, awake, follow != .disabled else {
      removeTap()
      return
    }
    if AXIsProcessTrusted() {
      if tap == nil {
        let mask = CGEventMask(1) << NSEvent.EventType.systemDefined.rawValue
        if let port = CGEvent.tapCreate(
          tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
          eventsOfInterest: mask, callback: filterMedia,
          userInfo: Unmanaged.passUnretained(self).toOpaque()),
          let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        {
          tap = port
          source = src
          CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
          CGEvent.tapEnable(tap: port, enable: true)
        }
      } else if !ready {
        recoverTap()
      }
    } else if tap != nil {
      removeTap()
    }
    // No key logging or input monitoring permission. Poll only for consent and tap health.
    let interval: TimeInterval = ready ? 30 : 2
    watcher = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
      self?.reconcile()
    }
    watcher?.tolerance = interval / 5
  }
  func recoverTap() {
    cancel()
    guard running, awake, follow != .disabled, let tap else { return }
    if CFMachPortIsValid(tap) { CGEvent.tapEnable(tap: tap, enable: true) } else { removeTap() }
  }
  private func removeTap() {
    cancel()
    captured.removeAll()
    if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
    if let tap { CFMachPortInvalidate(tap) }
    tap = nil
    source = nil
  }
  func cancel() {
    generation += 1
    heldKey = nil
    timer?.invalidate()
    timer = nil
    hold.cancel()
    if hud.target != nil { hud.hide() }
  }
  func filter(_ event: NSEvent) -> Bool {
    guard follow != .disabled, awake, let key = BrightnessKey(event) else { return false }
    if !key.pressed {
      guard captured.remove(key.direction) != nil else { return false }
      if heldKey == key.direction {
        heldKey = nil
        timer?.invalidate()
        timer = nil
        hold.release(key)
      }
      return true
    }
    if key.repeated { return captured.contains(key.direction) }
    captured.insert(key.direction)
    let time = ProcessInfo.processInfo.systemUptime
    // Some keyboards send repeated downs without the repeat bit. Recover if a
    // release was lost while macOS switched sessions or input devices.
    if heldKey == key.direction && time - pressedAt < 4 { return true }
    pressedAt = time
    heldKey = key.direction
    pressID += 1
    let id = pressID
    let epoch = generation
    timer?.invalidate()
    timer = nil
    hold.cancel()
    // Return from the tap before doing any window or UI work.
    DispatchQueue.main.async { [weak self] in
      guard let self, epoch == self.generation, !self.blocked() else { return }
      self.route(key, press: id, epoch: epoch)
    }
    return true
  }
  private func route(_ key: BrightnessKey, press: Int, epoch: Int) {
    let snapshot = ScreenMap.capture()
    let mode = follow
    let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
    let ownScreen = NSApp.keyWindow.flatMap { $0.isVisible ? $0.screen?.lynxID : nil }
    let isLynx = pid == ProcessInfo.processInfo.processIdentifier || ownScreen != nil
    let started = ProcessInfo.processInfo.systemUptime
    lookup.async { [weak self] in
      var window: CGRect?
      if let pid, mode == .active, !isLynx, snapshot.frames.count > 1 {
        window = ScreenMap.focusedFrame(pid: pid)
      }
      let target =
        mode == .active && ownScreen != nil ? ownScreen : snapshot.target(mode, window: window)
      DispatchQueue.main.async { [weak self] in
        guard let self, epoch == self.generation, !self.blocked(), let target,
          ProcessInfo.processInfo.systemUptime - started < 0.5
        else { return }
        self.begin(key, screen: target, press: press)
      }
    }
  }
  private func begin(_ key: BrightnessKey, screen: DID, press: Int) {
    var stroke = BrightnessHold()
    let now = ProcessInfo.processInfo.systemUptime
    guard stroke.begin(key, target: screen, now: now), step(stroke, holding: false) else { return }
    // A tap can finish before the focus lookup returns. It still gets exactly one step.
    guard pressID == press, heldKey == key.direction else { return }
    hold = stroke
    let repeatTimer = Timer(fire: Date(timeIntervalSinceNow: 0.31), interval: 0.070, repeats: true)
    { [weak self] timer in
      guard let self, self.pressID == press, self.heldKey == key.direction, !self.blocked(),
        self.step(self.hold, holding: true)
      else {
        timer.invalidate()
        return
      }
    }
    repeatTimer.tolerance = 0.004
    timer = repeatTimer
    RunLoop.main.add(repeatTimer, forMode: .common)
  }
  private func step(_ stroke: BrightnessHold, holding: Bool) -> Bool {
    guard let id = stroke.target, active(id), CGDisplayIsAsleep(id) == 0 else { return false }
    guard let screen = dashboard.displays.first(where: { $0.id == id && $0.valid }),
      let current = screen.keyboardLevel
    else {
      hud.show(id, level: nil, message: "Brightness unavailable")
      return false
    }
    guard
      let next = stroke.level(current, now: ProcessInfo.processInfo.systemUptime, holding: holding)
    else { return false }
    if next != current { screen.setLight(next) }
    hud.show(id, level: next)
    return next > 1 && next < 100
  }
}

extension Controller {
  func addFollowMenu(_ menu: NSMenu) {
    let root = NSMenuItem(title: "Brightness follows", action: nil, keyEquivalent: "")
    let sub = NSMenu()
    for mode in BrightnessFollow.allCases {
      let item = NSMenuItem(
        title: mode.label, action: #selector(selectFollow(_:)), keyEquivalent: "")
      item.representedObject = mode.rawValue
      item.target = self
      item.state = mode == brightnessKeys.follow ? .on : .off
      sub.addItem(item)
    }
    root.submenu = sub
    menu.addItem(root)
    if brightnessKeys.follow != .disabled && !brightnessKeys.ready {
      let grant = NSMenuItem(
        title: "Enable brightness keys…", action: #selector(showAccess), keyEquivalent: "")
      grant.target = self
      menu.addItem(grant)
    }
  }
  @objc func selectFollow(_ item: NSMenuItem) {
    guard let value = item.representedObject as? String,
      let mode = BrightnessFollow(rawValue: value)
    else { return }
    if mode != .disabled && !AXIsProcessTrusted() {
      let notice = NSAlert()
      notice.messageText = "Use the brightness keys with Lynx?"
      notice.informativeText =
        "macOS requests broad control of your Mac. Lynx uses this access to route brightness keys and locate the focused window. You can keep using the sliders without it."
      notice.addButton(withTitle: "Continue")
      notice.addButton(withTitle: "Cancel")
      guard notice.runModal() == .alertFirstButtonReturn else { return }
    }
    brightnessKeys.select(mode)
  }
  @objc func showAccess() {
    brightnessKeys.askForAccess()
    if !brightnessKeys.ready,
      let url = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    {
      NSWorkspace.shared.open(url)
    }
  }
}
