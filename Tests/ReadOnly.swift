import ColorSync
import CoreGraphics
import Foundation

@main struct Checks {
  static func main() throws {
    precondition(DDCFrame.bytes(.brightness) == [0x82, 0x01, 0x10, 0xfd])
    let output = DDCFrame.bytes(.brightness, value: 85)
    precondition(output.dropLast().elementsEqual([0x84, 0x03, 0x10, 0, 85]))
    precondition(output.reduce(UInt8(0x6e ^ 0x51), ^) == 0)
    var response: [UInt8] = [0x6e, 0x88, 2, 0, 0x10, 0, 0, 100, 0, 85]
    response.append(response.reduce(0x50, ^))
    precondition(DDCFrame.decode(response, .brightness)?.value == 85)
    precondition(DDCFrame.decode(response, .saturation) == nil)
    precondition(DDCFrame.decode([], .brightness) == nil)
    response[9] = 1
    precondition(DDCFrame.decode(response, .brightness) == nil)
    print("PASS  DDC request, write frame and response validation")
    for m in Mode.allCases {
      precondition(
        Mode.enabled(paired: true, lidOpen: true, canDisconnect: true, current: m).count == 4)
      precondition(
        Mode.enabled(paired: false, lidOpen: true, canDisconnect: true, current: m).isEmpty)
      precondition(
        Mode.enabled(paired: true, lidOpen: false, canDisconnect: true, current: m).isEmpty)
    }
    precondition(
      Mode.enabled(paired: true, lidOpen: true, canDisconnect: false, current: .extend) == [
        .mirror, .extend,
      ])
    print("PASS  Paired displays, single display, closed lid and fallback modes")
    let baseline = Layout().description
    for id in Layout().live {
      guard let o = Options(id) else { continue }
      precondition(o.resolutions.contains { $0.dimensions == o.current.dimensions })
      precondition(o.rates.contains { $0.stamp == o.current.stamp })
      if let alt = o.alternate {
        precondition(alt.highDensity != o.current.highDensity)
        print("PASS  Mode selection", o.current.stamp, "→", alt.stamp)
      }
      if builtin(id) {
        print("Laptop brightness", LaptopLight.read(id) as Any)
        continue
      }
      if let port = MonitorPort.matching(id) {
        print("External hardware brightness", port.read(.brightness) as Any)
        print("External hardware saturation", port.read(.saturation) as Any)
      }
      guard let p = ColorSyncProfileCreateWithDisplayID(id)?.takeRetainedValue(),
        Colour.Entry(id) != nil
      else { continue }
      let baselineTags = ColorSyncProfileCopyData(p, nil).takeRetainedValue() as Data
      for amount in [80, 100, 110, 125] {
        let copy = try Colour.data(p, amount)
        let output = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(
          UUID().uuidString + ".icc")
        try copy.write(to: output)
        defer { try? FileManager.default.removeItem(at: output) }
        let result = ColorSyncProfileCreateWithURL(output as CFURL, nil)!.takeRetainedValue()
        precondition(ColorSyncProfileVerify(result, nil, nil))
        precondition(
          ColorSyncProfileCopyDescriptionString(result)!.takeRetainedValue() as String
            == "Lynx \(amount)%")
      }
      precondition(ColorSyncProfileCopyData(p, nil).takeRetainedValue() as Data == baselineTags)
      print("PASS  Generated separate profiles. Kept original data intact.")
    }
    precondition(baseline == Layout().description)
    print("PASS  Display layout unchanged")
  }
}
