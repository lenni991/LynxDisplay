import Cocoa
import SwiftUI

/// Explicitly opt in. Exercises the slider handlers with a small reversible range.
@main struct VerifyHardware {
  static func pump(_ seconds: Double) {
    RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
  }
  static func now() -> Double { ProcessInfo.processInfo.systemUptime }
  static func verify(_ id: DID) -> Bool {
    let mac = builtin(id)
    let port = mac ? nil : MonitorPort.matching(id)
    let initial = mac ? LaptopLight.read(id) : port?.read(.brightness)?.percent
    guard let initial, initial > 10, initial <= 100 else {
      print("No suitable brightness reading")
      return false
    }
    let display = DisplayControl(id, name: mac ? "MacBook" : "External")
    let prefs = UserDefaults.standard
    let preference = prefs.object(forKey: display.lightKey)
    var restored = false
    defer {
      display.invalidate()
      if !restored {
        pump(0.4)
        if mac {
          _ = LaptopLight.write(id, initial)
        } else if let p = port, let maximum = p.read(.brightness)?.maxValue {
          _ = p.write(
            .brightness, Int((initial * Double(maximum) / 100).rounded()), maximum: maximum)
        }
      }
      prefs.set(preference, forKey: display.lightKey)
    }
    display.refresh()
    pump(0.6)
    guard display.light != nil else { return false }
    let start = now()
    display.editLight(true)
    for i in [1, 2, 3, 4, 3, 2, 1, 2, 3, 4, 5] {
      display.setLight(initial - Double(i))
      pump(0.008)
    }
    let released = now()
    display.editLight(false)
    pump(0.53)
    let ramp = display.recordedCalls()
    let result = mac ? LaptopLight.read(id) : port?.read(.brightness)?.percent
    display.editLight(true)
    for i in [4, 3, 2, 1, 0] {
      display.setLight(initial - Double(i))
      pump(0.006)
    }
    display.editLight(false)
    pump(0.53)
    let final = mac ? LaptopLight.read(id) : port?.read(.brightness)?.percent
    restored = abs((final ?? -100) - initial) < 0.1
    let success =
      restored && abs((result ?? -100) - (initial - 5)) < 0.75 && display.warning == nil
      && ramp.filter { $0.1 < released }.count > 1
    print(
      success ? "PASS" : "FAIL", display.name, "start/target/observed/restored", initial,
      initial - 5, result as Any, final as Any)
    print(
      "writes", ramp.count, "during drag", ramp.filter { $0.1 < released }.count, "first send ms",
      String(format: "%.2f", ((ramp.first?.1 ?? start) - start) * 1000),
      "last delivery after release ms",
      String(format: "%.2f", max(0, ((ramp.last?.2 ?? released) - released) * 1000)))
    return success
  }
  static func main() {
    guard CommandLine.arguments.contains("--live-brightness") else { exit(2) }
    _ = NSApplication.shared
    let start = Layout().description
    let checks = Layout().live.map(verify)
    exit(checks.allSatisfy { $0 } && !checks.isEmpty && start == Layout().description ? 0 : 1)
  }
}
