import AppKit
import SwiftUI

/// Exercise the AppKit target and action chain with an isolated value. No screen writes.
@main struct ControlChecks {
  static func main() {
    _ = NSApplication.shared
    func find(_ v: NSView) -> NSSlider? {
      if let s = v as? NSSlider { return s }
      for child in v.subviews { if let s = find(child) { return s } }
      return nil
    }
    for step in [1.0, 5.0] {
      var observed: [Double] = []
      var states: [Bool] = []
      let test = LevelControl(
        title: "Test", limits: (step == 5 ? 80...125 : 1...100), value: 90, step: step,
        update: { observed.append($0) }, edit: { states.append($0) })
      let hosting = NSHostingView(rootView: test.frame(width: 218, height: 22))
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 218, height: 22), styleMask: .borderless,
        backing: .buffered, defer: false)
      window.contentView = hosting
      window.displayIfNeeded()
      hosting.layoutSubtreeIfNeeded()
      guard let slider = find(hosting) else { fatalError("No native slider") }
      slider.doubleValue = 92.9
      precondition(slider.sendAction(slider.action, to: slider.target))
      let round = step == 5 ? 95.0 : 93.0
      precondition(observed == [round] && states == [true, false])
      let event = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
        windowNumber: window.windowNumber, context: nil, characters: "",
        charactersIgnoringModifiers: "", isARepeat: false, keyCode: 123)!
      slider.keyDown(with: event)
      precondition(observed.last == round - step)
      print("PASS  Slider action and keyboard step", step)
      if step == 1 {
        // Exercise native cell tracking and deliver each action in-process.
        // No global events or display settings are involved.
        observed.removeAll()
        states.removeAll()
        slider.doubleValue = 50
        slider.layoutSubtreeIfNeeded()
        let knob = (slider.cell as! NSSliderCell).knobRect(flipped: slider.isFlipped)
        let start = NSPoint(x: knob.midX, y: knob.midY)
        let cell = slider.cell as! NSSliderCell
        var last = start
        guard cell.startTracking(at: start, in: slider) else {
          print("Cannot start tracking")
          exit(1)
        }
        for dx: CGFloat in [10, 30, 60, 35, 0, -25, -45, -15, 0] {
          let next = NSPoint(x: start.x + dx, y: start.y)
          guard cell.continueTracking(last: last, current: next, in: slider) else { exit(2) }
          precondition(slider.isContinuous && slider.sendAction(slider.action, to: slider.target))
          last = next
        }
        cell.stopTracking(last: last, current: last, in: slider, mouseIsUp: true)
        guard observed.count == 9, let high = observed.max(), let low = observed.min(),
          let final = observed.last,
          high > 70, low < 38, abs(final - 50) <= 1, observed.allSatisfy({ $0.rounded() == $0 })
        else {
          print("FAIL  Pointer drag or release")
          exit(1)
        }
        print("PASS  Native cell drag, reversal and release", observed)
      }
    }
  }
}
