import Cocoa
import ServiceManagement
import SwiftUI

extension Controller {
  func setupMenu() {
    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    item.button?.image = Mark.chosen.image()
    brightnessKeys.hud.anchor = item.button
    item.button?.toolTip = "LynxDisplay • \(keys)"
    item.button?.target = self
    item.button?.action = #selector(statusPressed)
    item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    dashboard.keyText = keys
    dashboard.chooseMode = { [weak self] mode in
      guard let self, !self.confirming, !self.inProgress else { return }
      self.controls.dismiss()
      self.choose(mode)
    }
    dashboard.changeMode = { [weak self] id, mode in self?.previewMode(id, mode) }
    dashboard.settingsMenu = { [weak self] in self?.optionsMenu() }
    dashboard.update(restore: true)
    controls.prepare(dashboard)
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(refreshSoon), name: NSWorkspace.didWakeNotification, object: nil)
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(refreshSoon), name: NSWorkspace.screensDidWakeNotification,
      object: nil)
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(hideControls), name: NSWorkspace.activeSpaceDidChangeNotification,
      object: nil)
    #if LYNX_TESTING
      if CommandLine.arguments.contains("--live-drag") {
        verifyLiveDrag()
        return
      }
      if CommandLine.arguments.contains("--test-follow")
        || CommandLine.arguments.contains("--live-keys")
      {
        keyTests(live: CommandLine.arguments.contains("--live-keys"))
        return
      }
      if CommandLine.arguments.contains("--outside-test") {
        checkOutsideClick()
        return
      }
      if CommandLine.arguments.contains("--check-menu") {
        checkMenu()
        return
      }
      if CommandLine.arguments.contains("--live-preview")
        || CommandLine.arguments.contains("--click-test")
        || CommandLine.arguments.contains("--live-modes")
      {
        MenuTest(self).start()
        return
      }
      if CommandLine.arguments.contains("--capture") {
        self.captureOwnWindow()
        return
      }
    #endif
    #if !LYNX_TESTING
      brightnessKeys.blocked = { [weak self] in self?.inProgress ?? true }
      brightnessKeys.start()
    #endif
    if !shortcutsOK {
      errorMessage("A shortcut is already in use. Choose another shortcut in Lynx settings.")
    }
  }
  @objc func hideControls(_ notification: Notification) { controls.dismiss() }
  @objc func statusPressed() {
    if NSApp.currentEvent?.type == .rightMouseUp {
      optionsMenu()
      return
    }
    if controls.isVisible {
      controls.dismiss()
      return
    }
    openControls(click: NSEvent.mouseLocation)
  }
  func openControls(click: NSPoint? = nil) {
    guard !inProgress, let button = item?.button else { return }
    if confirming {
      panel.makeKeyAndOrderFront(nil)
      return
    }
    if panel.isVisible { hide() }
    guard let window = button.window else { return }
    // Each display can have a menu bar, but AppKit exposes one status button.
    let rect = window.convertToScreen(button.convert(button.bounds, to: nil))
    let clicked = click.flatMap { point in NSScreen.screens.first { $0.frame.contains(point) } }
    guard let screen = clicked ?? window.screen ?? NSScreen.main else { return }
    let sameBar = screen.frame.intersects(rect)
    let x = sameBar ? rect.midX : (click?.x ?? screen.visibleFrame.midX)
    if dashboard.keyText != keys { dashboard.keyText = keys }
    if dashboard.hoverMode != nil { dashboard.hoverMode = nil }
    controls.present(on: screen, iconX: x)
    // Present cached controls before reading the displays. Revalidate on every open.
    DispatchQueue.main.async { [weak self] in
      guard let self, self.controls.isVisible else { return }
      self.dashboard.update()
    }
  }
  func optionsMenu() {
    controls.dismiss()
    guard let b = item?.button else { return }
    let menu = NSMenu()
    menu.delegate = self
    menu.popUp(positioning: nil, at: NSPoint(x: 0, y: b.bounds.minY - 3), in: b)
  }
  @objc func chooseIcon(_ sender: NSMenuItem) {
    guard let choice = Mark(rawValue: sender.title) else { return }
    dashboard.selectedGlyph = choice
    UserDefaults.standard.set(choice.rawValue, forKey: "glyph")
    item.button?.image = choice.image()
  }
  @objc func toggleRestore() {
    dashboard.restoreLight.toggle()
    UserDefaults.standard.set(dashboard.restoreLight, forKey: "restoreLight")
    if dashboard.restoreLight {
      for d in dashboard.displays {
        if let light = d.light { UserDefaults.standard.set(light, forKey: d.lightKey) }
      }
    }
  }
  @objc func refreshSoon() {
    refreshJob?.cancel()
    let job = DispatchWorkItem { [weak self] in self?.dashboard.update(restore: true) }
    refreshJob = job
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.85, execute: job)
  }
  func previewMode(_ id: DID, _ choice: CGDisplayMode) {
    guard !inProgress, !confirming, let old = CGDisplayCopyDisplayMode(id),
      old.stamp != choice.stamp
    else { return }
    controls.dismiss()
    inProgress = true
    let identity = key(id)
    let previous = ModePreview(screen: id, identity: identity, before: old, after: choice)
    modeChange = previous
    do {
      let session = PreviewSession()
      try session.start(previous)
      self.session = session
      checkPreview(previous, session: session, attempts: 30)
    } catch {
      inProgress = false
      modeChange = nil
      errorMessage(error.localizedDescription)
    }
  }
  private func checkPreview(_ preview: ModePreview, session: PreviewSession, attempts: Int) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
      guard self.session === session else { return }
      if session.running && preview.isCurrent {
        self.inProgress = false
        self.askToKeep()
      } else if session.running && attempts > 0 {
        self.checkPreview(preview, session: session, attempts: attempts - 1)
      } else {
        self.undoPreview()
        self.errorMessage("macOS could not preview that mode.")
      }
    }
  }
  func undoPreview(restoreExtend: Bool = false) {
    guard let p = modeChange else { return }
    inProgress = true
    modeChange = nil
    clearPrompt()
    session?.close()
    session = nil
    finishUndo(p, attempts: 20, restoreExtend: restoreExtend)
  }
  private func finishUndo(_ preview: ModePreview, attempts: Int, restoreExtend: Bool) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.07) {
      if preview.connected
        && CGDisplayCopyDisplayMode(preview.screen)?.stamp != preview.before.stamp
      {
        if attempts > 0 {
          self.finishUndo(preview, attempts: attempts - 1, restoreExtend: restoreExtend)
          return
        }
        do { try Options.revert(preview) } catch {
          self.errorMessage("Could not restore the previous mode. " + error.localizedDescription)
        }
      }
      self.inProgress = false
      if restoreExtend { self.reset() }
      self.switcher.remember()
      self.dashboard.update()
    }
  }
  func acceptPreview() {
    guard let preview = modeChange else { return }
    guard preview.isCurrent else {
      undoPreview()
      return
    }
    do {
      // Avoid committing a temporary single-screen arrangement across sessions.
      try Options.set(preview.after, id: preview.screen, permanent: Layout().mode == .extend)
      session?.close()
      session = nil
      modeChange = nil
      clearPrompt()
      switcher.remember()
      dashboard.update()
    } catch {
      undoPreview()
      errorMessage(error.localizedDescription)
    }
  }
}
