import AppKit
import SwiftUI

/// Deliver complete AppKit drags to the actual view. No global input or monitor writes.
@main struct DragChecks {
  static func slider(_ root: NSView) -> NSSlider? {
    if let s = root as? NSSlider { return s }
    return root.subviews.lazy.compactMap { slider($0) }.first
  }
  static func main() {
    let _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: -320, y: 1250, width: 193, height: 22), styleMask: .borderless,
      backing: .buffered, defer: false)
    var values: [Double] = []
    var edits: [Bool] = []
    let wrap = LevelControl(
      title: "Test", limits: 1...100, value: 1, update: { values.append($0) },
      edit: { edits.append($0) })
    let host = NSHostingView(rootView: wrap.frame(width: 193, height: 22))
    window.contentView = host
    window.alphaValue = 0.01
    window.ignoresMouseEvents = true
    window.orderFrontRegardless()
    window.displayIfNeeded()
    host.layoutSubtreeIfNeeded()
    guard let bar = slider(host) else { fatalError("No native slider") }
    func send(_ type: NSEvent.EventType, x: Double, y: Double) {
      let pt = bar.convert(NSPoint(x: x, y: y), to: nil)
      let event = NSEvent.mouseEvent(
        with: type, location: pt, modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
        context: nil, eventNumber: 1, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!
      window.sendEvent(event)
    }
    func verify(_ ok: Bool, _ label: String) {
      guard ok else {
        print("FAIL", label, "values", values, "edits", edits, "slider", bar.doubleValue)
        exit(1)
      }
    }
    func drag(_ points: [(Double, Double)], to goal: Double, from initial: Double, grip: Double = 0)
    {
      edits = []
      values = []
      bar.doubleValue = initial
      let knob = (bar.cell as! NSSliderCell).knobRect(flipped: bar.isFlipped)
      send(.leftMouseDown, x: knob.midX + grip, y: knob.midY)
      for point in points.dropLast() { send(.leftMouseDragged, x: point.0, y: point.1) }
      let last = points.last!
      send(.leftMouseUp, x: last.0, y: last.1)
      verify(
        bar.doubleValue == goal && values.last == goal && edits == [true, false],
        "final value should be \(goal)")
      verify(values.allSatisfy { (1...100).contains($0) }, "out of range")
    }
    let w = bar.bounds.width
    drag([(w + 70, -160)], to: 100, from: 1)
    drag([(w * 0.65, 4), (w + 3, 80), (w + 180, 80)], to: 100, from: 15)
    drag([(w + 300, 8), (-300, 8)], to: 1, from: 50)
    drag([(-300, 8), (w + 500, 800)], to: 100, from: 75)
    let pad = (bar.cell as! NSSliderCell).knobRect(flipped: bar.isFlipped).width / 2
    drag([(w - pad, 7)], to: 100, from: 45, grip: pad - 1)
    drag([(pad, 7)], to: 1, from: 55, grip: -pad + 1)
    print("PASS  Both endpoints with off-centre knob grips")
    var seed: UInt64 = 104729
    func random(_ n: Int) -> Int {
      seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      return Int((seed >> 32) % UInt64(n))
    }
    for _ in 0..<2000 {
      var sequence = [(Double, Double)]()
      for _ in 0..<random(7) {
        sequence.append((Double(random(2000) - 800), Double(random(1200) - 600)))
      }
      let right = random(2) == 1
      sequence.append(
        (right ? w + Double(random(450)) : -Double(random(450)), Double(random(1600) - 800)))
      drag(sequence, to: right ? 100 : 1, from: Double(random(97) + 2))
    }
    print("PASS  2,000 randomized drags with off-slider releases")
    print("PASS  Coalesced mouse-up, out-of-bounds endpoint and rapid reversals")
  }
}
