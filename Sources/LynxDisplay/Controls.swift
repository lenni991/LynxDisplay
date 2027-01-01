import Cocoa
import Combine

final class DisplayControl: ObservableObject, Identifiable {
  let id: DID, name: String, identity: String, laptop: Bool
  @Published var modes: Options?
  @Published var light: Double?
  @Published var saturation: Double?
  @Published var reading = true
  @Published var warning: String?
  var hardwareColour: Measure?
  // The monitor handle and last hardware result are confined to the output queue.
  private let output = DispatchQueue(label: "app.lynxdisplay.backlight", qos: .userInteractive)
  private var port: MonitorPort?
  private var maximum = 0
  private var lastSent = false
  private var probedColour = false
  private var refreshID = 0
  private var verifying: DispatchWorkItem?
  private var dragging = false
  private var dirty = false
  private var removed = false
  private var revision = 0
  var baseColour: Double = 100
  var inUse = false
  var valid: Bool { online(id) && key(id) == identity }
  var lightKey: String { "light." + identity }
  var connected: Bool { valid && active(id) && !mirrored(id) }
  var isProfile: Bool { hardwareColour == nil }
  #if LYNX_TESTING
    private var calls = [(Double, Double, Double)]()
    func recordedCalls() -> [(Double, Double, Double)] { output.sync { calls } }
  #endif
  private let interval: Double
  private lazy var stream = BrightnessStream(queue: output, spacing: interval) {
    [weak self] level in
    guard let self, self.valid else { return }
    #if LYNX_TESTING
      let started = ProcessInfo.processInfo.systemUptime
      defer { self.calls.append((level, started, ProcessInfo.processInfo.systemUptime)) }
    #endif
    if self.laptop {
      self.lastSent = LaptopLight.write(self.id, level)
    } else {
      guard let link = self.port, self.maximum > 0 else {
        self.lastSent = false
        return
      }
      let n = Int((level * Double(self.maximum) / 100).rounded())
      self.lastSent = link.write(.brightness, n, maximum: self.maximum)
    }
  }

  init(_ id: DID, name: String) {
    self.id = id
    self.name = name
    identity = key(id)
    laptop = builtin(id)
    // Measured on the P27h-20. Other DDC devices start at the conservative 50 ms cadence.
    let fastPanel = CGDisplayVendorNumber(id) == 12462 && CGDisplayModelNumber(id) == 25065
    interval = laptop ? 1.0 / 120.0 : (fastPanel ? 0.010 : 0.050)
    modes = Options(id)
  }

  func invalidate() {
    removed = true
    revision += 1
    verifying?.cancel()
    stream.cancel()
  }

  func refresh(restore: Bool = false, connectionChanged: Bool = false) {
    guard valid, !removed else { return }
    if connectionChanged || modes?.current.stamp != CGDisplayCopyDisplayMode(id)?.stamp {
      modes = Options(id)
    }
    guard !inUse, !dragging, !dirty else { return }
    let token = revision
    refreshID += 1
    let check = refreshID
    if laptop {
      light = LaptopLight.read(id)
      reading = false
      restoreLight(restore)
      return
    }
    let inspect = connectionChanged || !probedColour
    // First populate brightness, then test for colour control separately. DDC devices that
    // lack saturation no longer run three failed probes on every menu opening.
    let delay: Double = light == nil || connectionChanged ? 0 : 0.35
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
      guard let self, self.refreshID == check, self.revision == token, !self.dragging, !self.removed
      else { return }
      self.output.async {
        guard self.valid else { return }
        if connectionChanged || self.port == nil || self.maximum == 0 {
          self.port = MonitorPort.matching(self.id)
        }
        let observed = self.port?.read(.brightness, attempts: 1)
        if let observed { self.maximum = observed.maxValue }
        DispatchQueue.main.async {
          guard self.revision == token, self.refreshID == check, self.valid, !self.removed,
            !self.dragging
          else { return }
          if let observed {
            self.light = observed.percent
            self.warning = nil
          } else if self.light == nil {
            self.warning = "Check DDC/CI or reconnect the display."
          }
          self.reading = false
          self.restoreLight(restore)
          if inspect && !self.dirty { self.inspectColour(token) }
        }
      }
    }
  }

  private func inspectColour(_ token: Int) {
    output.async { [weak self] in
      guard let self, self.valid else { return }
      let observed = self.port?.read(.saturation, attempts: 1)
      let profile = observed == nil ? Colour.Entry(self.id)?.level : nil
      DispatchQueue.main.async {
        guard !self.removed, !self.inUse, self.valid, self.revision == token else { return }
        self.probedColour = true
        self.hardwareColour = observed
        if let observed {
          if self.saturation == nil { self.baseColour = observed.percent }
          self.saturation = observed.percent
        } else {
          self.saturation = profile.map(Double.init)
        }
      }
    }
  }

  func restoreLight(_ allowed: Bool) {
    guard allowed, UserDefaults.standard.bool(forKey: "restoreLight"), let observed = light,
      let saved = UserDefaults.standard.object(forKey: lightKey) as? Double,
      abs(saved - observed) > 0.5,
      Layout().live.filter({ key($0) == identity }).count == 1
    else { return }
    setLight(saved)
  }

  var keyboardLevel: Double? {
    guard !removed, !dragging, !inUse else { return nil }
    if laptop && !dirty, let current = LaptopLight.read(id) {
      if current != light { light = current }
    }
    if light == nil && !reading { refresh() }
    return light
  }
  func editLight(_ started: Bool) {
    dragging = started
    if started {
      // Invalidate any in-flight read, including one started before this press.
      refreshID += 1
      revision += 1
      verifying?.cancel()
    } else if dirty {
      verifyWhenSettled()
    } else if !laptop && !probedColour {
      inspectColour(revision)
    }
  }

  func setLight(_ value: Double) {
    guard !removed, value.isFinite, let before = light else { return }
    let target = max(1, min(value, 100))
    guard before != target || warning != nil else { return }
    revision += 1
    light = target
    dirty = true
    if warning != nil { warning = nil }
    stream.submit(target)
    if !dragging { verifyWhenSettled() }
  }

  private func verifyWhenSettled(retry: Bool = true) {
    verifying?.cancel()
    guard let target = light else { return }
    let token = revision
    let task = DispatchWorkItem { [weak self] in
      guard let self, self.revision == token, !self.dragging, !self.removed else { return }
      self.output.async {
        guard self.valid else { return }
        // A delayed write must finish before its verification read.
        if self.stream.pending {
          DispatchQueue.main.async {
            guard self.revision == token, !self.removed, !self.dragging else { return }
            self.verifyWhenSettled(retry: retry)
          }
          return
        }
        if self.laptop {
          let actual = LaptopLight.read(self.id)
          self.finish(token, actual, self.lastSent ? nil : "Brightness unavailable.")
          return
        }
        let observed = self.port?.read(.brightness, attempts: 1)
        if let observed, abs(observed.percent - target) <= max(0.51, 50 / Double(observed.maxValue))
        {
          self.finish(token, observed.percent, nil)
          return
        }
        guard retry else {
          // A failed read may contain a previous drag position. Keep the desired
          // position and show the error until a fresh hardware refresh.
          self.finish(
            token, nil,
            observed == nil
              ? "Could not verify brightness. Check DDC/CI."
              : "The monitor did not confirm this brightness.")
          return
        }
        self.stream.increaseSpacing(to: 0.05)
        if let refreshed = MonitorPort.matching(self.id) { self.port = refreshed }
        // Do not write an old target directly from a retry. Submit in UI order
        // through the same single slot used by the slider and keyboard.
        DispatchQueue.main.async {
          guard self.revision == token, !self.removed, !self.dragging else { return }
          self.stream.submit(target)
          self.verifyWhenSettled(retry: false)
        }
      }
    }
    verifying = task
    DispatchQueue.main.asyncAfter(deadline: .now() + (laptop ? 0.070 : 0.12), execute: task)
  }
  private func finish(_ token: Int, _ observed: Double?, _ message: String?) {
    DispatchQueue.main.async { [weak self] in
      guard let self, self.revision == token, !self.removed, !self.dragging else { return }
      self.dirty = false
      self.warning = message
      if let observed {
        if self.light?.rounded() != observed.rounded() { self.light = observed }
        if message == nil { UserDefaults.standard.set(observed, forKey: self.lightKey) }
      }
      if !self.laptop && !self.probedColour { self.inspectColour(token) }
    }
  }
  func applyColour() {
    guard valid, let level = saturation else { return }
    warning = nil
    if let hw = hardwareColour {
      let n = Int((level * Double(hw.maxValue) / 100).rounded())
      output.async {
        guard self.valid else { return }
        let link = MonitorPort.matching(self.id)
        _ = link?.write(.saturation, n, maximum: hw.maxValue)
        let actual = link?.read(.saturation)
        DispatchQueue.main.async {
          self.saturation = actual?.percent ?? hw.percent
          if actual?.value != n { self.warning = "The monitor declined saturation." }
        }
      }
    } else {
      guard let entry = Colour.Entry(id) else {
        warning = "Colour profile unavailable."
        return
      }
      let previous = entry.custom
      do {
        try entry.apply(Int(level))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) {
          guard self.valid, self.saturation == level else { return }
          if Colour.Entry(self.id)?.level != Int(level) {
            try? entry.set(previous)
            self.saturation = Double(entry.level)
            self.warning = "Could not apply the profile. Check Display Settings."
          }
        }
      } catch {
        warning = error.localizedDescription
        saturation = Double(entry.level)
      }
    }
  }
}

final class Dashboard: ObservableObject {
  @Published var displays: [DisplayControl] = []
  @Published var selectedGlyph = Mark.chosen
  @Published var keyText = "⌃⌥P"
  @Published var expanded: DID?
  @Published var restoreLight = UserDefaults.standard.bool(forKey: "restoreLight")
  var changeMode: ((DID, CGDisplayMode) -> Void)?
  @Published var mode: Mode?
  @Published var modeAvailability = Set<Mode>()
  @Published var hoverMode: Mode?
  var externalName = "External"
  var chooseMode: ((Mode) -> Void)?
  var settingsMenu: (() -> Void)?
  func update(restore: Bool = false) {
    let layout = Layout()
    mode = layout.mode
    modeAvailability = Mode.enabled(
      paired: layout.others.count == 1 && layout.internalID != nil, lidOpen: openLid(),
      canDisconnect: Switcher().singleSupported, current: mode)
    let live = layout.live.sorted { builtin($0) && !builtin($1) }
    let screens = NSScreen.screens
    let old = displays
    displays = live.map { id in
      if let existing = old.first(where: { $0.id == id && $0.valid }) { return existing }
      let display = screens.first {
        ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
          == id
      }
      let label = display?.localizedName ?? "External monitor"
      let name = builtin(id) ? "MacBook" : (label == "P27h-20" ? "Lenovo P27h-20" : label)
      if !builtin(id) { externalName = label.contains("P27h-20") ? "Lenovo" : "External" }
      return DisplayControl(id, name: name)
    }
    for d in old where !displays.contains(where: { $0 === d }) { d.invalidate() }
    for d in displays {
      d.refresh(restore: restore && !old.contains(where: { $0 === d }), connectionChanged: restore)
    }
  }
}
