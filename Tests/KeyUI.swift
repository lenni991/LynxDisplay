import AppKit
import Foundation

// A separate, disposable front application so the focus lookup runs across processes.
enum FocusFixture {
  static func run() -> Never {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    guard let id = DID(CommandLine.arguments.last ?? ""),
      let screen = NSScreen.screens.first(where: { $0.lynxID == id })
    else { exit(2) }
    let area = screen.visibleFrame
    let window = NSWindow(
      contentRect: NSRect(x: area.midX - 134, y: area.midY - 42, width: 268, height: 84),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.title = "Lynx · Brightness check"
    let label = NSTextField(labelWithString: "Checking this display…")
    label.frame = NSRect(x: 0, y: 31, width: 268, height: 20)
    label.alignment = .center
    window.contentView?.addSubview(label)
    window.makeKeyAndOrderFront(nil)
    app.activate(ignoringOtherApps: true)
    window.setFrameOrigin(NSPoint(x: area.midX - 134, y: area.midY - 42))
    DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
      window.orderOut(nil)
      exit(0)
    }
    app.run()
    exit(0)
  }
}
enum KeyCheckError: Error { case failed(String) }
extension Controller {
  func keyTests(live: Bool) {
    Timer.scheduledTimer(withTimeInterval: 0.7, repeats: false) { _ in
      do {
        try self.checkFollow(live: live)
        exit(0)
      } catch {
        print("FAIL", error)
        exit(1)
      }
    }
  }
  private func checkFollow(live: Bool) throws {
    func check(_ ok: Bool, _ label: String) throws {
      if !ok { throw KeyCheckError.failed(label) }
    }
    func pump(_ duration: Double) {
      let end = Date(timeIntervalSinceNow: duration)
      while Date() < end { RunLoop.main.run(until: min(end, Date(timeIntervalSinceNow: 0.01))) }
    }
    let suite = "app.lynxdisplay.tests." + UUID().uuidString
    let prefs = UserDefaults(suiteName: suite)!
    defer { prefs.removePersistentDomain(forName: suite) }
    let driver = KeyDriver(dashboard, defaults: prefs)
    driver.hud.anchor = item.button
    defer { driver.stop() }
    func media(_ code: Int, down: Bool, repeatFlag: Int = 0, flags: NSEvent.ModifierFlags = [])
      -> Bool
    {
      let state = (down ? 0xa00 : 0xb00) | repeatFlag
      let e = NSEvent.otherEvent(
        with: .systemDefined, location: .zero,
        modifierFlags: flags.union(NSEvent.ModifierFlags(rawValue: UInt(state))),
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil, subtype: 8,
        data1: code << 16 | state, data2: -1)!
      return driver.filter(NSEvent(cgEvent: e.cgEvent!)!)
    }
    let menu = NSMenu()
    menuNeedsUpdate(menu)
    let modes = menu.item(withTitle: "Brightness follows")?.submenu?.items ?? []
    try check(
      modes.map { $0.title } == BrightnessFollow.allCases.map { $0.label }
        && modes.filter { $0.state == .on }.count == 1, "Settings menu")
    driver.start()
    try check(
      driver.follow == .disabled && !driver.ready
        && prefs.object(forKey: "offeredBrightnessAccess") == nil,
      "No permission requested on first launch")
    driver.stop()
    print("PASS  Fresh profile starts without the brightness event filter")
    driver.select(.disabled)
    try check(
      !media(2, down: true) && !media(3, down: true) && !driver.ready, "Disabled pass-through")
    driver.select(.cursor)
    try check(KeyDriver(dashboard, defaults: prefs).follow == .cursor, "Persistent mouse setting")
    driver.select(.active)
    try check(
      !media(3, down: true, flags: .option) && !media(2, down: true, flags: .command)
        && !media(1, down: true) && !media(16, down: true),
      "Modifier, volume, and play pass-through")
    try check(!media(3, down: true, repeatFlag: 1), "Orphan repeat")
    for x in [-4500, 0, 1900] {
      let frame = CGRect(x: x, y: 1200, width: 1560, height: 990)
      let visible = CGRect(x: x + 30, y: 1210, width: 1530, height: 944)
      for inset: CGFloat? in [nil, 1, 75, 260, 500, 1510, 5000] {
        let point = ControlsPanel.position(
          screen: frame, visible: visible, safeTop: 36,
          iconX: frame.maxX - (inset ?? 0))
        try check(
          point.x >= visible.minX && point.x + Paper.width <= visible.maxX
            && point.y == visible.maxY - 5, "Control panel bounds")
        let rect = LightHUD.placement(
          frame: frame, visible: visible, safeTop: 36, anchorInset: inset)
        try check(visible.contains(rect) && rect.maxY == visible.maxY - 9, "Menu meter bounds")
        if inset == 500 { try check(rect.midX == frame.maxX - 500, "Meter under icon") }
      }
    }
    print("PASS  Menu bar edges, hidden icon, offset and notched screens")
    let original = Layout().description
    let initial = dashboard.displays.map { $0.light }
    driver.pause()
    try check(!media(2, down: true), "Pause")
    driver.resume()
    try check(media(3, down: true), "Queue")
    driver.select(.disabled)
    pump(0.18)
    try check(
      initial == dashboard.displays.map { $0.light } && driver.hud.target == nil,
      "Cancel pending command")
    driver.select(.active)
    if !live {
      let empty = KeyDriver(Dashboard(), defaults: prefs)
      empty.select(.cursor)
      try check(media(2, down: false) == false, "Orphan up")
      let down = NSEvent.otherEvent(
        with: .systemDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
        context: nil, subtype: 8, data1: 0x20a00, data2: -1)!
      try check(empty.filter(down), "Unsupported display key")
      pump(0.16)
      try check(
        empty.hud.target == ScreenMap.capture().cursor && empty.hud.visible,
        "Unsupported display feedback")
      empty.stop()
      try check(!empty.hud.visible && !empty.ready, "Disable cleans up")
    }
    print(
      "PASS  Default, settings menu, persistence, unsupported keys, disable, sleep and cancellation"
    )
    let before = NSWorkspace.shared.frontmostApplication?.processIdentifier
    for screen in NSScreen.screens {
      guard let id = screen.lynxID else { continue }
      driver.hud.show(id, level: 62)
      print("Display", id, "menu meter", driver.hud.frame, "visible bounds", screen.visibleFrame)
      try check(
        driver.hud.frame == driver.hud.placement(on: screen)
          && abs(screen.visibleFrame.maxY - driver.hud.frame.maxY - 9) < 1.1, "HUD top alignment")
      pump(0.12)
      try check(driver.hud.visible && screen.frame.contains(driver.hud.frame), "HUD placement")
      try check(
        NSWorkspace.shared.frontmostApplication?.processIdentifier == before, "HUD stole focus")
      if CommandLine.arguments.contains("--capture-hud"),
        let number = NSApp.windows.first(where: { $0.isVisible && $0.frame == driver.hud.frame })?
          .windowNumber
      {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-x", "-o", "-l", String(number), "Meter.png"]
        try p.run()
        p.waitUntilExit()
      }
    }
    pump(1.19)
    try check(!driver.hud.visible, "HUD dismissal")
    print("PASS  Brightness indicator appeared on each screen, preserved focus and dismissed")
    guard live else { return }
    guard let exe = Bundle.main.executableURL, Layout().mode == .extend,
      dashboard.displays.count == 2
    else { throw KeyCheckError.failed("Start with both screens in Extend") }
    let previous = NSWorkspace.shared.frontmostApplication
    defer { previous?.activate(options: []) }
    func actual(_ d: DisplayControl) -> Double? {
      if d.laptop { return LaptopLight.read(d.id) }
      return MonitorPort.matching(d.id)?.read(.brightness)?.percent
    }
    for display in dashboard.displays.reversed() {
      guard let other = dashboard.displays.first(where: { $0.id != display.id }),
        let base = actual(display), let untouched = actual(other), base > 25
      else { throw KeyCheckError.failed("Initial hardware readings") }
      let fixture = Process()
      fixture.executableURL = exe
      fixture.arguments = ["--focus-fixture", String(display.id)]
      try fixture.run()
      let saved = UserDefaults.standard.object(forKey: display.lightKey)
      defer {
        driver.cancel()
        if fixture.isRunning { fixture.terminate() }
        if let current = actual(display), abs(current - base) > 0.15 {
          display.setLight(base)
          pump(0.55)
        }
        UserDefaults.standard.set(saved, forKey: display.lightKey)
      }
      pump(0.6)
      try check(
        NSWorkspace.shared.frontmostApplication?.processIdentifier == fixture.processIdentifier,
        "Test window focus")
      let frame = ScreenMap.focusedFrame(pid: fixture.processIdentifier)
      try check(
        frame != nil && ScreenMap.capture().target(.active, window: frame) == display.id,
        "External process focus lookup")
      let writes = other.recordedCalls().count
      try check(media(3, down: true) && media(3, down: false), "Tap consumption")
      pump(0.46)
      let after = actual(display)
      try check(
        driver.hud.target == display.id && abs((after ?? -10) - base + 5) < 0.7,
        "Tap result \(String(describing:after))")
      try check(media(2, down: true) && media(2, down: false), "Reverse tap")
      pump(0.38)
      try check(abs((actual(display) ?? -10) - base) < 0.7, "Reverse result")
      for code in [3, 3, 2, 2] {
        try check(media(code, down: true) && media(code, down: false), "Rapid alternation")
      }
      pump(0.47)
      try check(abs((actual(display) ?? -10) - base) < 0.7, "Rapid tap result")
      try check(media(3, down: true), "Hold")
      pump(0.44)
      try check(media(3, down: true, repeatFlag: 1) && media(3, down: false), "Hold release")
      pump(0.36)
      let held = actual(display) ?? -10
      let count = display.recordedCalls().count
      pump(0.19)
      try check(
        held < base - 6 && held > base - 20 && count == display.recordedCalls().count,
        "Held key stopped \(held)")
      display.setLight(base)
      pump(0.48)
      let final = actual(display) ?? -10
      try check(abs(final - base) < 0.15, "Restore")
      try check(other.recordedCalls().count == writes, "Wrong display changed")
      let second = actual(other) ?? -10
      try check(
        abs(second - untouched) < 0.75, "Non-target hardware changed \(untouched) -> \(second)")
      print(
        "PASS ", display.name, "initial, tap, hold, restored", base, after ?? -1, held, final,
        "other display remained", second)
    }
    try check(original == Layout().description, "Layout changed")
  }
}

extension Controller {
  func verifyLiveDrag() {
    Timer.scheduledTimer(withTimeInterval: 0.9, repeats: false) { _ in
      do {
        try self.dragOnMonitor()
        exit(0)
      } catch {
        print("FAIL", error)
        exit(1)
      }
    }
  }
  private func dragOnMonitor() throws {
    func pump(_ seconds: Double) {
      let end = Date(timeIntervalSinceNow: seconds)
      while Date() < end { RunLoop.main.run(until: min(end, Date(timeIntervalSinceNow: 0.006))) }
    }
    func sliders(_ parent: NSView) -> [NSSlider] {
      if let level = parent as? NSSlider { return [level] }
      return parent.subviews.flatMap { sliders($0) }
    }
    let initial = Layout().description
    guard Layout().mode == .extend, let external = dashboard.displays.first(where: { !$0.laptop }),
      let internalID = Layout().internalID, let laptop = LaptopLight.read(internalID),
      let port = MonitorPort.matching(external.id), let start = port.read(.brightness),
      start.percent >= 90, start.maxValue == 100
    else { throw KeyCheckError.failed("Requires Extend and a DDC monitor at 90% or higher.") }
    let previous = UserDefaults.standard.object(forKey: external.lightKey)
    defer {
      controls.dismiss()
      external.editLight(false)
      if external.light != start.percent { external.setLight(start.percent) }
      pump(0.53)
      if port.read(.brightness)?.value != start.value {
        _ = port.write(.brightness, start.value, maximum: start.maxValue)
        pump(0.2)
      }
      UserDefaults.standard.set(previous, forKey: external.lightKey)
      print("Final monitor brightness", port.read(.brightness)?.value as Any)
    }
    openControls()
    pump(0.3)
    guard let view = controls.contentViewController?.view, let window = view.window,
      let bar = sliders(view).first(where: {
        $0.accessibilityLabel() == external.name + " brightness"
      })
    else { throw KeyCheckError.failed("Menu slider") }
    func pointer(_ type: NSEvent.EventType, _ x: Double, _ y: Double) {
      let point = bar.convert(CGPoint(x: x, y: y), to: nil)
      let event = NSEvent.mouseEvent(
        with: type, location: point, modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
        context: nil, eventNumber: 1, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!
      window.sendEvent(event)
    }
    for i in 0..<12 {
      if i % 3 == 0 {
        dashboard.update()
        pump(0.31)
      }
      let width = bar.bounds.width
      pointer(.leftMouseDown, width * 0.887, bar.bounds.midY)
      if i % 2 == 1 {
        pointer(.leftMouseDragged, width * 0.92, 3)
        pump(i % 3 == 0 ? 0.025 : 0.004)
        pointer(.leftMouseDragged, width * 0.9, 4)
      }
      pointer(.leftMouseUp, width + Double(i * 14), i % 2 == 0 ? -110 : 120)
      guard bar.doubleValue == 100, external.light == 100 else {
        throw KeyCheckError.failed("Immediate endpoint \(i)")
      }
      for _ in 0..<15 {
        pump(0.025)
        guard bar.doubleValue == 100, external.light == 100 else {
          throw KeyCheckError.failed("Snap-back \(i)")
        }
      }
      let check = port.read(.brightness)
      guard check?.value == 100, external.warning == nil, controls.isVisible else {
        throw KeyCheckError.failed(
          "Hardware or menu \(i) \(String(describing:check)) \(String(describing:external.warning))"
        )
      }
      print("PASS  Drag", i + 1, "UI", bar.doubleValue, "hardware", check!.value)
    }
    guard Layout().description == initial, abs((LaptopLight.read(internalID) ?? -1) - laptop) < 0.5
    else { throw KeyCheckError.failed("Other display changed") }
    print(
      "PASS  External menu slider stayed at 100% after every fast release, other display unchanged")
  }
}
