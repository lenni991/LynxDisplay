import Cocoa

extension CGDisplayMode {
  var highDensity: Bool { pixelWidth > width && pixelHeight > height }
  var dimensions: String { "\(width) × \(height)" }
  var frequency: String {
    if refreshRate < 1 { return "Variable" }
    return
      (abs(refreshRate.rounded() - refreshRate) < 0.01
      ? String(Int(refreshRate.rounded())) : String(format: "%.2f", refreshRate)) + " Hz"
  }
  var stamp: String { dimensions + "-\(pixelWidth)-\(pixelHeight)-" + frequency }
}

final class Options {
  let current: CGDisplayMode
  let all: [CGDisplayMode]
  init?(_ display: DID) {
    guard let mode = CGDisplayCopyDisplayMode(display) else { return nil }
    current = mode
    let flags = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
    let raw = CGDisplayCopyAllDisplayModes(display, flags) as? [CGDisplayMode] ?? []
    var known = Set<String>()
    all = ([mode] + raw).filter { $0.isUsableForDesktopGUI() && known.insert($0.stamp).inserted }
  }
  private func collectResolutions() -> [CGDisplayMode] {
    var seen = Set<String>()
    return all.sorted {
      if $0.highDensity != $1.highDensity { return $0.highDensity == current.highDensity }
      return abs($0.refreshRate - current.refreshRate) < abs($1.refreshRate - current.refreshRate)
    }.filter { seen.insert($0.dimensions).inserted }.sorted {
      ($0.width, $0.height) > ($1.width, $1.height)
    }
  }
  lazy var resolutions = collectResolutions()
  lazy var rates = collectRates()
  lazy var alternate = collectAlternate()
  private func collectRates() -> [CGDisplayMode] {
    all.filter { $0.dimensions == current.dimensions && $0.highDensity == current.highDensity }
      .sorted { $0.refreshRate > $1.refreshRate }
  }
  private func collectAlternate() -> CGDisplayMode? {
    let ratio = Double(current.width) / Double(current.height)
    func score(_ m: CGDisplayMode) -> Double {
      let scale = abs(log(Double(m.width) / Double(current.width)))
      let aspect = abs(Double(m.width) / Double(m.height) - ratio)
      return scale + aspect * 6 + abs(m.refreshRate - current.refreshRate) / 500
    }
    return all.filter {
      $0.highDensity != current.highDensity
        && abs(Double($0.width) / Double($0.height) - ratio) < 0.035
    }.min { score($0) < score($1) }
  }
  static func set(_ mode: CGDisplayMode, id: DID, permanent: Bool = false) throws {
    guard let present = Options(id)?.all.first(where: { $0.stamp == mode.stamp })
    else { throw Problem("This mode is unavailable. Check the display connection.") }
    try configure(present, id: id, permanent: permanent)
  }
  // A switch to 1× can remove the previous HiDPI mode from the freshly advertised list.
  // The snapshot is tied to one physical screen and only used to undo its preview.
  static func revert(_ snapshot: ModePreview) throws {
    guard snapshot.connected else { throw Problem("Display connection changed.") }
    try configure(snapshot.before, id: snapshot.screen, permanent: false)
  }
  private static func configure(_ mode: CGDisplayMode, id: DID, permanent: Bool) throws {
    guard active(id), !mirrored(id) else { throw Problem("Check the display connection.") }
    var temp: CGDisplayConfigRef?
    guard CGBeginDisplayConfiguration(&temp) == .success, let config = temp else {
      throw Problem("Display settings are busy.")
    }
    guard CGConfigureDisplayWithDisplayMode(config, id, mode, nil) == .success else {
      CGCancelDisplayConfiguration(config)
      throw Problem("macOS declined that resolution.")
    }
    guard CGCompleteDisplayConfiguration(config, permanent ? .permanently : .forAppOnly) == .success
    else { throw Problem("macOS declined that display mode.") }
    guard CGDisplayCopyDisplayMode(id)?.stamp == mode.stamp else {
      throw Problem("macOS did not confirm the requested resolution.")
    }
  }
}

struct ModePreview {
  let screen: DID, identity: String, before: CGDisplayMode, after: CGDisplayMode
  var connected: Bool { online(screen) && key(screen) == identity }
  var isCurrent: Bool { connected && CGDisplayCopyDisplayMode(screen)?.stamp == after.stamp }
}
