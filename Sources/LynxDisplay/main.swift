import Carbon.HIToolbox
import Cocoa
import ServiceManagement
import SwiftUI

if CommandLine.arguments.dropFirst().first == "--hold-preview" { PreviewSession.runHelper() }

#if LYNX_TESTING
  if CommandLine.arguments.contains("--focus-fixture") { FocusFixture.run() }
#endif
let signature = OSType(0x4453_504C)
let app = NSApplication.shared

let controller = Controller()

func keyReceived(
  _ handler: EventHandlerCallRef?, _ event: EventRef?, _ ctx: UnsafeMutableRawPointer?
) -> OSStatus {
  guard let event = event else { return OSStatus(eventNotHandledErr) }
  var hot = EventHotKeyID()
  let result = GetEventParameter(
    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
    MemoryLayout<EventHotKeyID>.size, nil, &hot)
  guard result == noErr && hot.signature == signature else { return OSStatus(eventNotHandledErr) }
  controller.pressed(hot.id)
  return noErr
}

final class Controller: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
  let switcher = Switcher(), state = PickerState()
  let controls = ControlsPanel(), dashboard = Dashboard()
  lazy var brightnessKeys = KeyDriver(dashboard)
  var modeChange: ModePreview?
  var session: PreviewSession?
  var refreshJob: DispatchWorkItem?
  var item: NSStatusItem!
  var panel: Panel!
  var primary: EventHotKeyRef?, rescue: EventHotKeyRef?
  var inProgress = false, confirming = false
  var countdown: Timer?
  // Preserve the shortcut on upgrades. New installs leave Print available.
  var useAlternative =
    (UserDefaults.standard.object(forKey: "alternateP") as? Bool)
    ?? !UserDefaults.standard.bool(forKey: "offeredBrightnessAccess")
  var keys: String { useAlternative ? "⌃⌥P" : "⌘P" }
  var screenCheck: DispatchWorkItem?
  var lastSingle: Mode?
  var shortcutsOK: Bool { primary != nil && rescue != nil }
  var externalName = "External"
  func bind(_ alt: Bool) -> Bool {
    var newRef: EventHotKeyRef?
    let flags = alt ? controlKey | optionKey : cmdKey
    guard
      RegisterEventHotKey(
        UInt32(kVK_ANSI_P), UInt32(flags), EventHotKeyID(signature: signature, id: 1),
        GetApplicationEventTarget(), 0, &newRef) == noErr
    else { return false }
    if let old = primary { UnregisterEventHotKey(old) }
    primary = newRef
    useAlternative = alt
    return true
  }
  func applicationDidFinishLaunching(_ note: Notification) {
    NSApp.setActivationPolicy(.accessory)
    panel = Panel()
    panel.delegate = self
    panel.keyAction = { [weak self] event in self?.keyInput(event) ?? false }
    var spec = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    let result = InstallEventHandler(GetApplicationEventTarget(), keyReceived, 1, &spec, nil, nil)
    if result == noErr {
      _ = bind(useAlternative)
      RegisterEventHotKey(
        UInt32(kVK_ANSI_P), UInt32(controlKey | optionKey | shiftKey),
        EventHotKeyID(signature: signature, id: 2), GetApplicationEventTarget(), 0, &rescue)
    }
    switcher.remember()
    rememberName()
    #if LYNX_TESTING
      if CommandLine.arguments.contains("--check-keys") {
        checkKeys()
        return
      }
    #endif
    setupMenu()
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    if item != nil { openControls() }
    return true
  }
  func applicationWillTerminate(_ note: Notification) {
    brightnessKeys.stop()
    if let p = primary { UnregisterEventHotKey(p) }
    if let r = rescue { UnregisterEventHotKey(r) }
  }
  func rememberName() {
    for screen in NSScreen.screens {
      if let n = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
        !builtin(n.uint32Value)
      {
        externalName =
          screen.localizedName.contains("P27h-20")
          ? "Lenovo" : String(screen.localizedName.prefix(20))
      }
    }
  }
  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    func add(_ title: String, _ selector: Selector?) -> NSMenuItem {
      let entry = NSMenuItem(title: title, action: selector, keyEquivalent: "")
      entry.target = self
      menu.addItem(entry)
      return entry
    }
    _ = add("LynxDisplay", nil)
    _ = add("Display controls", #selector(openFromMenu))
    _ = add("Show displays" + (primary == nil ? "" : "    \(keys)"), #selector(showFromMenu))
    _ = add("Restore Extend" + (rescue == nil ? "" : "    ⌃⌥⇧P"), #selector(reset))
    _ = add("Display Settings…", #selector(settings))
    menu.addItem(.separator())
    _ = add(
      useAlternative ? "Use ⌘P instead of Print" : "Use ⌃⌥P instead of ⌘P", #selector(changeKeys))
    addFollowMenu(menu)
    let restore = add("Restore brightness on reconnect", #selector(toggleRestore))
    restore.state = dashboard.restoreLight ? .on : .off
    let glyph = add("Menu bar icon", nil)
    let sub = NSMenu()
    for mark in Mark.allCases {
      let entry = NSMenuItem(
        title: mark.rawValue, action: #selector(chooseIcon(_:)), keyEquivalent: "")
      entry.target = self
      entry.image = mark.image()
      entry.state = mark == Mark.chosen ? .on : .off
      sub.addItem(entry)
    }
    glyph.submenu = sub
    let login = add("Open at Login", #selector(toggleLogin))
    login.state = SMAppService.mainApp.status == .enabled ? .on : .off
    menu.addItem(.separator())
    _ = add("Quit LynxDisplay", #selector(quit))
  }
  @objc func openFromMenu() { DispatchQueue.main.async { self.openControls() } }
  @objc func showFromMenu() { DispatchQueue.main.async { self.showPicker() } }
  @objc func changeKeys() {
    guard bind(!useAlternative) else {
      errorMessage("The other shortcut is already in use.")
      return
    }
    UserDefaults.standard.set(useAlternative, forKey: "alternateP")
    dashboard.keyText = keys
    item.button?.toolTip = "LynxDisplay • \(keys)"
  }
  @objc func toggleLogin() {
    do {
      let login = SMAppService.mainApp
      if login.status == .enabled {
        try login.unregister()
      } else {
        if login.status != .requiresApproval { try login.register() }
        if login.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
      }
    } catch { errorMessage(error.localizedDescription) }
  }
  @objc func settings() {
    controls.dismiss()
    if !confirming { hide() }
    if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") {
      NSWorkspace.shared.open(url)
    }
  }
  @objc func quit() { NSApp.terminate(nil) }
  func errorMessage(_ body: String) {
    #if LYNX_TESTING
      print("FAIL  Unexpected alert", body, Layout().description)
      exit(1)
    #else
      let panel = NSAlert()
      panel.messageText = "LynxDisplay"
      panel.informativeText = body
      panel.addButton(withTitle: "OK")
      panel.runModal()
    #endif
  }
  func pressed(_ id: UInt32) {
    if id == 2 {
      reset()
      return
    }
    if id == 1 { showPicker() }
  }
  func keyInput(_ e: NSEvent) -> Bool {
    let k = Int(e.keyCode)
    if inProgress { return true }
    if e.isARepeat && ![kVK_UpArrow, kVK_DownArrow].contains(k) { return true }
    if confirming {
      if k == kVK_Escape { cancelPrompt() }
      if k == kVK_Return || k == kVK_ANSI_KeypadEnter { keep() }
      return true
    }
    if k == kVK_Escape {
      hide()
      return true
    }
    if k == kVK_UpArrow {
      state.move(-1)
      return true
    }
    if k == kVK_DownArrow || k == kVK_Tab {
      state.move(1)
      return true
    }
    if k == kVK_Return || k == kVK_ANSI_KeypadEnter || k == kVK_Space {
      if let m = Mode(rawValue: state.selected) { choose(m) }
      return true
    }
    let row = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4]
    let pad = [kVK_ANSI_Keypad1, kVK_ANSI_Keypad2, kVK_ANSI_Keypad3, kVK_ANSI_Keypad4]
    if let i = row.firstIndex(of: k) ?? pad.firstIndex(of: k), let m = Mode(rawValue: i + 1) {
      choose(m)
      return true
    }
    return false
  }
  func showPicker() {
    if controls.isVisible { controls.dismiss() }
    guard !inProgress else { return }
    if confirming {
      panel.makeKeyAndOrderFront(nil)
      return
    }
    if panel.isVisible {
      state.move(1)
      return
    }
    rememberName()
    state.shortcut = keys
    state.external = externalName
    state.current = Layout().mode
    state.selected = state.current?.rawValue ?? 3
    state.hover = nil
    let root = Picker(state: state, action: choose, settings: settings)
    panel.show(
      root,
      on: NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }))
  }
  func hide() {
    panel.orderOut(nil)
    panel.contentView = nil
  }
  func windowDidResignKey(_ notification: Notification) {
    if !confirming && panel.isVisible { panel.orderOut(nil) }
  }
  func choose(_ m: Mode) {
    guard !inProgress && !confirming else { return }
    brightnessKeys.cancel()
    switcher.changed = false
    hide()
    if Layout().mode == m { return }
    inProgress = true
    DispatchQueue.main.async {
      do {
        try self.switcher.apply(m)
        self.lastSingle = (m == .external || m == .laptop) ? m : nil
        if self.lastSingle != nil {
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
            self.inProgress = false
            if Layout().mode == m { self.askToKeep() } else { self.reset() }
          }
        } else {
          self.inProgress = false
        }
      } catch {
        if self.switcher.changed { try? self.switcher.recover() }
        self.inProgress = false
        self.errorMessage(error.localizedDescription)
      }
    }
  }
  func askToKeep() {
    confirming = true
    state.seconds = 15
    state.preview = modeChange.map {
      $0.after.dimensions + " · " + $0.after.frequency
        + ($0.after.highDensity ? " · HiDPI" : " · 1×")
    }
    panel.show(KeepPanel(state: state, keep: keep, revert: cancelPrompt), on: NSScreen.main)
    countdown = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
      guard let self = self else { return }
      self.state.seconds -= 1
      if self.state.seconds <= 0 { self.cancelPrompt() }
    }
  }
  func cancelPrompt() {
    if modeChange != nil { undoPreview() } else { reset() }
  }
  func keep() {
    if modeChange != nil { acceptPreview() } else { clearPrompt() }
  }
  func clearPrompt() {
    countdown?.invalidate()
    countdown = nil
    confirming = false
    hide()
  }
  @objc func reset() {
    guard !inProgress else { return }
    if modeChange != nil {
      undoPreview(restoreExtend: true)
      return
    }
    clearPrompt()
    inProgress = true
    lastSingle = nil
    defer { inProgress = false }
    if Layout().mode == .extend {
      switcher.remember()
      return
    }
    do { try switcher.recover() } catch { errorMessage(error.localizedDescription) }
  }
  func applicationDidChangeScreenParameters(_ notification: Notification) {
    controls.dismiss()
    brightnessKeys.cancel()
    refreshSoon()
    screenCheck?.cancel()
    let work = DispatchWorkItem { [weak self] in
      guard let self = self, !self.inProgress, self.lastSingle != nil else { return }
      let s = Layout()
      if s.live.isEmpty || (self.lastSingle == .external && s.others.isEmpty && openLid()) {
        self.reset()
      } else if s.mode == .extend {
        self.lastSingle = nil
        if self.confirming && self.modeChange == nil { self.keep() }
      }
    }
    screenCheck = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.85, execute: work)
  }

}
app.delegate = controller
app.run()
