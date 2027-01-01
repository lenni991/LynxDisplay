import Foundation

/// A single slot between the slider and hardware. A busy monitor always receives the newest
/// value on the next available tick. Moving the slider never postpones a scheduled tick.
final class BrightnessStream {
  private let lock = NSLock()
  private let queue: DispatchQueue
  private var latest: Double?
  private var scheduled = false
  private var nextStart = DispatchTime.now()
  private var spacing: Double
  private let send: (Double) -> Void
  init(queue: DispatchQueue, spacing: Double, send: @escaping (Double) -> Void) {
    self.queue = queue
    self.spacing = spacing
    self.send = send
  }

  func submit(_ value: Double) {
    guard value.isFinite else { return }
    lock.lock()
    latest = value
    if !scheduled {
      scheduled = true
      schedule()
    }
    lock.unlock()
  }

  var pending: Bool {
    lock.lock()
    defer { lock.unlock() }
    return scheduled && latest != nil
  }
  // Called on the serial output queue when the last write was missed.
  func increaseSpacing(to seconds: Double) { spacing = max(spacing, seconds) }

  private func schedule() {
    queue.asyncAfter(deadline: nextStart) { [weak self] in self?.drain() }
  }
  private func drain() {
    lock.lock()
    let target = latest
    latest = nil
    lock.unlock()
    let started = DispatchTime.now()
    if let target { send(target) }
    lock.lock()
    nextStart = started + spacing
    if latest != nil { schedule() } else { scheduled = false }
    lock.unlock()
  }

  /// Discard a queued value when a screen leaves the layout.
  func cancel() {
    lock.lock()
    latest = nil
    lock.unlock()
  }
}
