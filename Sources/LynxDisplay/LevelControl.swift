import AppKit
import SwiftUI

/// Keep native focus and accessibility while using a narrower level indicator.
private final class LevelCell: NSSliderCell {
  override func drawBar(inside rect: NSRect, flipped: Bool) {
    let knob = knobRect(flipped: flipped)
    let inset = max(3, knob.width * 0.5)
    let bar = NSRect(
      x: rect.minX + inset, y: floor(knob.midY) - 1.5, width: max(0, rect.width - 2 * inset),
      height: 3)
    NSColor.labelColor.withAlphaComponent(0.16).setFill()
    NSBezierPath(roundedRect: bar, xRadius: 1.5, yRadius: 1.5).fill()
    NSColor.controlAccentColor.setFill()
    let level = NSRect(
      x: bar.minX, y: bar.minY, width: max(0, min(bar.width, knob.midX - bar.minX)),
      height: bar.height)
    NSBezierPath(roundedRect: level, xRadius: 1.5, yRadius: 1.5).fill()
  }
  override func drawKnob(_ rect: NSRect) {
    let size: CGFloat = isHighlighted ? 12 : 10
    let c = NSPoint(x: rect.midX.rounded(), y: floor(rect.midY))
    let circle = NSBezierPath(
      ovalIn: NSRect(x: c.x - size / 2, y: c.y - size / 2, width: size, height: size))
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.23)
    shadow.shadowBlurRadius = 1.6
    shadow.shadowOffset = NSSize(width: 0, height: -0.5)
    shadow.set()
    NSColor(white: 0.99, alpha: 1).setFill()
    circle.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSColor.black.withAlphaComponent(0.18).setStroke()
    circle.lineWidth = 0.5
    circle.stroke()
  }
}

private final class Track: NSSlider {
  var edited: ((Bool) -> Void)?
  var moved: ((Double) -> Void)?
  var adjusting = false
  var increment = 1.0
  private var grip: CGFloat = 0
  private var startX: CGFloat = 0
  private var movedDuringPress = false

  // Anchor coordinates to the slider even when the pointer leaves the popover.
  // Only horizontal motion matters. AppKit may coalesce every intermediate event.
  private func position(_ event: NSEvent) -> CGFloat? {
    guard let window else { return nil }
    let local: NSPoint
    if event.window === window {
      local = event.locationInWindow
    } else {
      let global =
        event.window?.convertPoint(toScreen: event.locationInWindow) ?? event.locationInWindow
      local = window.convertPoint(fromScreen: global)
    }
    let x = convert(local, from: nil).x
    return x.isFinite ? x : nil
  }
  private func seek(_ x: CGFloat) {
    guard let c = cell as? NSSliderCell else { return }
    let pad = c.knobRect(flipped: isFlipped).width / 2
    let span = bounds.width - 2 * pad
    guard span > 0 else { return }
    let fraction: CGFloat
    if x >= bounds.maxX - pad {
      fraction = 1
    } else if x <= bounds.minX + pad {
      fraction = 0
    } else {
      fraction = min(1, max(0, (x - grip - bounds.minX - pad) / span))
    }
    let raw = minValue + fraction * (maxValue - minValue)
    let next = min(maxValue, max(minValue, (raw / increment).rounded() * increment))
    if next != doubleValue {
      doubleValue = next
      change()
    }
  }
  override func mouseDown(with event: NSEvent) {
    guard isEnabled, let x = position(event), let c = cell as? NSSliderCell else { return }
    if adjusting { endTracking() }
    let knob = c.knobRect(flipped: isFlipped)
    startX = x
    let onKnob = x >= knob.minX && x <= knob.maxX
    grip = onKnob ? x - knob.midX : 0
    adjusting = true
    isHighlighted = true
    edited?(true)
    if !onKnob { seek(x) }
  }
  override func mouseDragged(with event: NSEvent) {
    guard adjusting, let x = position(event) else { return }
    movedDuringPress = true
    seek(x)
  }
  override func mouseUp(with event: NSEvent) {
    guard adjusting else { return }
    // A release must be sampled even if the last drag event never arrived.
    if let x = position(event), x != startX || movedDuringPress { seek(x) }
    endTracking()
  }
  private func endTracking() {
    guard adjusting else { return }
    adjusting = false
    movedDuringPress = false
    isHighlighted = false
    edited?(false)
  }
  override func viewWillMove(toWindow newWindow: NSWindow?) {
    if newWindow !== window { endTracking() }
    super.viewWillMove(toWindow: newWindow)
  }
  override func keyDown(with event: NSEvent) {
    let delta: Double
    switch event.keyCode {
    case 123, 125: delta = -increment
    case 124, 126: delta = increment
    default:
      super.keyDown(with: event)
      return
    }
    doubleValue = min(maxValue, max(minValue, doubleValue + delta))
    change()
  }
  @objc func change() {
    let next = min(maxValue, max(minValue, (doubleValue / increment).rounded() * increment))
    if !adjusting { edited?(true) }
    doubleValue = next
    moved?(next)
    if !adjusting { edited?(false) }
  }
}
struct LevelControl: NSViewRepresentable {
  let title: String
  let limits: ClosedRange<Double>
  let value: Double
  var step: Double = 1
  let update: (Double) -> Void
  let edit: (Bool) -> Void
  func makeNSView(context: Context) -> NSSlider {
    let track = Track(frame: NSRect(x: 0, y: 0, width: 160, height: 22))
    track.cell = LevelCell()
    track.isContinuous = true
    track.controlSize = .small
    track.focusRingType = .default
    track.target = track
    track.action = #selector(Track.change)
    track.setContentHuggingPriority(.defaultLow, for: .horizontal)
    track.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    return track
  }
  func updateNSView(_ view: NSSlider, context: Context) {
    guard let track = view as? Track else { return }
    track.setAccessibilityLabel(title)
    track.moved = update
    track.edited = edit
    track.increment = step
    track.altIncrementValue = step
    if !track.adjusting {
      track.minValue = limits.lowerBound
      track.maxValue = limits.upperBound
      track.doubleValue = value
    }
    track.setAccessibilityValueDescription("\(Int(value.rounded())) per cent")
  }
}
