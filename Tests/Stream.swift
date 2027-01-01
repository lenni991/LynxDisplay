import Foundation

/// Deterministic back-pressure and final-value checks with an artificial slow monitor.
@main struct StreamTests {
  static func main() {
    let q = DispatchQueue(label: "test.brightness")
    let started = DispatchSemaphore(value: 0)
    let release = DispatchSemaphore(value: 0)
    let landed = DispatchSemaphore(value: 0)
    var values: [Double] = []
    let stream = BrightnessStream(queue: q, spacing: 0.01) { value in
      values.append(value)
      if values.count == 1 {
        started.signal()
        release.wait()
      } else {
        landed.signal()
      }
    }
    stream.submit(20)
    precondition(started.wait(timeout: .now() + 2) == .success)
    for v in (1...5000) { stream.submit(Double(v % 100)) }
    stream.submit(88)
    release.signal()
    precondition(landed.wait(timeout: .now() + 2) == .success)
    q.sync { precondition(values == [20, 88]) }
    print("PASS  5,000 intermediate values coalesced, final target delivered")
    q.suspend()
    stream.submit(42)
    stream.cancel()
    stream.submit(.nan)
    q.resume()
    Thread.sleep(forTimeInterval: 0.03)
    q.sync { precondition(values == [20, 88]) }
    print("PASS  A removed display gets no pending updates")
    let done = DispatchSemaphore(value: 0)
    var trace: [Double] = []
    let reporting = BrightnessStream(queue: q, spacing: 0.010) { level in
      trace.append(level)
      if level == 99 { done.signal() }
    }
    for v in 1...60 {
      reporting.submit(Double(v))
      Thread.sleep(forTimeInterval: 0.002)
    }
    let during = q.sync { trace.count }
    reporting.submit(99)
    precondition(done.wait(timeout: .now() + 1) == .success)
    q.sync { precondition(trace.last == 99 && during > 2 && trace.count < 60) }
    print("PASS  Continuous input delivered", during, "updates during the drag")
  }
}
