import AppKit

enum BrightnessFollow: String, CaseIterable {
  case active, cursor, disabled
  var label: String {
    switch self {
    case .active: return "Active window"
    case .cursor: return "Mouse cursor"
    case .disabled: return "Disabled"
    }
  }
  init(saved: String?) { self = Self(rawValue: saved ?? "") ?? .disabled }
}

/// Only NX_SUBTYPE_AUX_CONTROL_BUTTONS, never ordinary function keys or typing.
struct BrightnessKey {
  let direction: Int
  let pressed: Bool
  let repeated: Bool
  let fine: Bool
  init?(subtype: Int, data: Int, flags: NSEvent.ModifierFlags) {
    guard subtype == 8 else { return nil }
    let packed = UInt32(truncatingIfNeeded: data)
    switch packed >> 16 {
    case 2: direction = 1
    case 3: direction = -1
    default: return nil
    }
    switch (packed >> 8) & 0xff {
    case 10: pressed = true
    case 11: pressed = false
    default: return nil
    }
    let modifiers = flags.intersection([.command, .control, .option, .shift])
    fine = modifiers == [.option, .shift]
    // Option opens Displays in macOS. Always let go of a key if modifiers changed.
    guard !pressed || modifiers.isEmpty || modifiers == .shift || fine else { return nil }
    repeated = (packed & 1) != 0
  }
  init?(_ event: NSEvent) {
    guard event.type == .systemDefined else { return nil }
    self.init(subtype: Int(event.subtype.rawValue), data: event.data1, flags: event.modifierFlags)
  }
}

/// All screen and window rectangles use Quartz coordinates, including negative origins.
struct ScreenMap {
  let frames: [(DID, CGRect)]
  let main: DID?
  let cursor: DID?
  func target(_ follow: BrightnessFollow, window: CGRect?) -> DID? {
    guard follow != .disabled, !frames.isEmpty else { return nil }
    if frames.count == 1 { return frames.first?.0 }
    let primary = frames.first(where: { $0.0 == main })?.0
    let mouse = frames.first(where: { $0.0 == cursor })?.0
    if follow == .cursor { return mouse ?? primary }
    if let window, !window.isEmpty, !window.isInfinite {
      var best: DID?
      var area: CGFloat = 0
      for (id, frame) in frames {
        let r = frame.intersection(window)
        guard !r.isEmpty else { continue }
        let w = r.width * r.height
        if w > area || (w == area && id == primary) {
          best = id
          area = w
        }
      }
      if let best { return best }
    }
    return primary ?? mouse
  }
}

/// A hold belongs to one screen. Ignore OS repeats because the timer below provides
/// the same rate even when key repeat has been disabled in Keyboard settings.
struct BrightnessHold {
  private(set) var direction = 0
  private(set) var target: DID?
  private(set) var fine = false
  private(set) var started: TimeInterval = 0
  mutating func begin(_ key: BrightnessKey, target: DID?, now: TimeInterval) -> Bool {
    guard key.pressed, !key.repeated else { return false }
    self.target = target
    direction = key.direction
    fine = key.fine
    started = now
    return target != nil
  }
  mutating func release(_ key: BrightnessKey) {
    if !key.pressed && key.direction == direction { cancel() }
  }
  mutating func cancel() {
    target = nil
    direction = 0
  }
  func level(_ current: Double, now: TimeInterval, holding: Bool) -> Double? {
    guard target != nil, current.isFinite, current >= 0, current <= 100, now >= started,
      now - started < 4
    else { return nil }
    let step: Double = fine ? 1 : (holding ? 3 : 5)
    if current < 1 && direction < 0 { return current }
    return max(1, min(100, current + Double(direction) * step))
  }
}
