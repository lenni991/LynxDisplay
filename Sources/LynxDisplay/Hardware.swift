import CoreGraphics
import Foundation
import IOKit

// Each optional API fails closed if the system stops exporting a symbol.
enum LaptopLight {
  typealias Getter = @convention(c) (DID, UnsafeMutablePointer<Float>) -> Int32
  typealias Setter = @convention(c) (DID, Float) -> Int32
  static let library = dlopen(
    "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
  private static let get = library.flatMap { dlsym($0, "DisplayServicesGetBrightness") }.map {
    unsafeBitCast($0, to: Getter.self)
  }
  private static let set = library.flatMap { dlsym($0, "DisplayServicesSetBrightness") }.map {
    unsafeBitCast($0, to: Setter.self)
  }
  static func read(_ id: DID) -> Double? {
    var level: Float = 0
    guard builtin(id), online(id), get?(id, &level) == 0, level.isFinite, level >= 0, level <= 1
    else { return nil }
    return Double(level) * 100
  }
  static func write(_ id: DID, _ percent: Double) -> Bool {
    guard builtin(id), online(id), percent.isFinite else { return false }
    return set?(id, Float(max(1, min(100, percent)) / 100)) == 0
  }
}
struct Measure {
  let value: Int
  let maxValue: Int
  var percent: Double { Double(value) * 100 / Double(maxValue) }
}
enum VCP: UInt8 {
  case brightness = 0x10
  case saturation = 0x8a
}
enum DDCFrame {
  static func bytes(_ code: VCP, value: Int? = nil) -> [UInt8] {
    let register = code.rawValue
    var payload: [UInt8]
    var seed: UInt8
    if let v = value {
      payload = [
        0x84, 3, register, UInt8(truncatingIfNeeded: v >> 8), UInt8(truncatingIfNeeded: v),
      ]
      seed = 0x6e ^ 0x51
    } else {
      payload = [0x82, 1, register]
      seed = 0x6e
    }
    return payload + [payload.reduce(seed, ^)]
  }
  static func decode(_ data: [UInt8], _ code: VCP) -> Measure? {
    guard data.count == 11, data[0] == 0x6e, data[1] == 0x88, data[2] == 2, data[3] == 0,
      data[4] == code.rawValue,
      data.reduce(0x50, ^) == 0
    else { return nil }
    let v = Int(data[8]) * 256 + Int(data[9])
    let m = Int(data[6]) * 256 + Int(data[7])
    return m > 0 && v <= m ? Measure(value: v, maxValue: m) : nil
  }
}
private enum AV {
  typealias Create = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
  typealias Copy = @convention(c) (CFTypeRef, UnsafeMutablePointer<Unmanaged<CFData>?>) -> IOReturn
  typealias Transfer =
    @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn
  static let lib = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY)
  static let create = lib.flatMap { dlsym($0, "IOAVServiceCreateWithService") }.map {
    unsafeBitCast($0, to: Create.self)
  }
  static let edid = lib.flatMap { dlsym($0, "IOAVServiceCopyEDID") }.map {
    unsafeBitCast($0, to: Copy.self)
  }
  static let write = lib.flatMap { dlsym($0, "IOAVServiceWriteI2C") }.map {
    unsafeBitCast($0, to: Transfer.self)
  }
  static let read = lib.flatMap { dlsym($0, "IOAVServiceReadI2C") }.map {
    unsafeBitCast($0, to: Transfer.self)
  }
}
final class MonitorPort {
  private let service: CFTypeRef
  let vendor, model, serial: UInt32
  init?(_ entry: io_service_t) {
    guard
      IORegistryEntryCreateCFProperty(entry, "Location" as CFString, kCFAllocatorDefault, 0)?
        .takeRetainedValue() as? String == "External",
      let s = AV.create?(nil, entry)?.takeRetainedValue()
    else { return nil }
    var edid: Unmanaged<CFData>?
    guard AV.edid?(s, &edid) == 0, let data = edid?.takeRetainedValue() as Data?, data.count >= 128
    else { return nil }
    service = s
    vendor = UInt32(data[8]) * 256 + UInt32(data[9])
    model = UInt32(data[11]) * 256 + UInt32(data[10])
    serial = data[12..<16].reversed().reduce(UInt32(0)) { ($0 << 8) + UInt32($1) }
  }
  static func list() -> [MonitorPort] {
    var iterator: io_iterator_t = 0
    guard
      IOServiceGetMatchingServices(
        kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iterator) == KERN_SUCCESS
    else { return [] }
    defer { IOObjectRelease(iterator) }
    var result = [MonitorPort]()
    while true {
      let node = IOIteratorNext(iterator)
      if node == 0 { break }
      defer { IOObjectRelease(node) }
      if let port = MonitorPort(node) { result.append(port) }
    }
    return result
  }
  static func matching(_ id: DID) -> MonitorPort? {
    guard !builtin(id), online(id) else { return nil }
    let vendor = CGDisplayVendorNumber(id)
    let model = CGDisplayModelNumber(id)
    let serial = CGDisplaySerialNumber(id)
    let options = list().filter { $0.vendor == vendor && $0.model == model }
    let matchingIDs = Layout().live.filter {
      CGDisplayVendorNumber($0) == vendor && CGDisplayModelNumber($0) == model
    }
    if options.count == 1 && matchingIDs.count == 1 { return options.first }
    let precise = options.filter { $0.serial == serial && serial != 0 }
    return precise.count == 1
      && matchingIDs.filter({ CGDisplaySerialNumber($0) == serial }).count == 1
      ? precise.first : nil
  }
  private func transmit(_ frame: [UInt8]) -> Bool {
    var payload = frame
    return payload.withUnsafeMutableBytes { bytes in
      guard let ptr = bytes.baseAddress else { return false }
      return AV.write?(service, 0x37, 0x51, ptr, UInt32(bytes.count)) == 0
    }
  }
  // All I²C transactions run on a per-display serial queue, off the UI thread.
  func read(_ code: VCP, attempts: Int = 3) -> Measure? {
    for attempt in 0..<attempts {
      if transmit(DDCFrame.bytes(code)) {
        Thread.sleep(forTimeInterval: 0.055)
        var response = [UInt8](repeating: 0, count: 11)
        if AV.read?(service, 0x37, 0, &response, 11) == 0,
          let value = DDCFrame.decode(response, code)
        {
          return value
        }
      }
      if attempt + 1 < attempts { Thread.sleep(forTimeInterval: 0.045) }
    }
    return nil
  }
  func write(_ code: VCP, _ value: Int, maximum: Int) -> Bool {
    guard maximum > 0, value >= 0, value <= maximum else { return false }
    let sent = transmit(DDCFrame.bytes(code, value: value))
    if code != .brightness { Thread.sleep(forTimeInterval: 0.055) }
    return sent
  }
}
