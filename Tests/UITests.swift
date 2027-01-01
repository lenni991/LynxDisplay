import AppKit
import Carbon.HIToolbox
import SwiftUI

extension Controller {
  func checkKeys() {
    print("Registered primary", keys, primary != nil, "and recovery", rescue != nil)
    let originalBinding = useAlternative
    guard bind(!originalBinding), bind(originalBinding) else { exit(1) }
    print("PASS  Can switch shortcuts and restore the original")
    precondition(shortcutsOK)
    var event: EventRef?
    var hot = EventHotKeyID(signature: signature, id: 1)
    CreateEvent(
      nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), GetCurrentEventTime(), 0,
      &event)
    SetEventParameter(
      event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
      MemoryLayout<EventHotKeyID>.size, &hot)
    let result = SendEventToEventTarget(event, GetApplicationEventTarget())
    if let event = event { ReleaseEvent(event) }
    print(
      "Menu event", result, "visible", panel.isVisible, "selected", state.selected, "frame",
      panel.frame)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
      print("Panel key", self.panel.isKeyWindow)
      let original = self.state.selected
      func send(_ code: Int) {
        self.panel.sendEvent(
          NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: self.panel.windowNumber, context: nil, characters: "",
            charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(code))!)
      }
      send(kVK_DownArrow)
      let moved = self.state.selected != original
      send(kVK_UpArrow)
      let returned = self.state.selected == original
      send(kVK_Escape)
      print("Arrow and escape", moved, returned, !self.panel.isVisible)
      print("Initial screens", Layout().description)
      guard moved && returned && !self.panel.isVisible && result == noErr else { exit(1) }
      exit(0)
    }
  }
}
extension Controller {
  func checkMenu() {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
      self.openControls()
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
        let top = self.controls.frame.maxY
        let size = self.controls.frame.size
        print(
          "Controls open", self.controls.isVisible, "size", size, "registered", self.shortcutsOK)
        let menu = NSMenu()
        self.menuNeedsUpdate(menu)
        print("Menu", menu.items.map { $0.title })
        print("Brightness", self.dashboard.displays.map { $0.light as Any })
        let colour = self.dashboard.displays.first(where: { $0.saturation != nil })
        self.dashboard.expanded = colour?.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
          print("Expanded", self.controls.frame.size)
          let good =
            self.controls.isVisible && self.shortcutsOK && self.controls.frame.maxY == top
            && (colour == nil || self.controls.frame.size.height > size.height)
          guard good else {
            print("FAIL Panel changed anchor while resizing")
            exit(1)
          }
          self.panel.makeKeyAndOrderFront(nil)
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            guard !self.controls.isVisible else {
              print("FAIL Panel stayed open after losing focus")
              exit(1)
            }
            self.panel.orderOut(nil)
            self.openControls()
            self.controls.sendEvent(
              NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: self.controls.windowNumber, context: nil,
                characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false,
                keyCode: UInt16(kVK_Escape))!)
            guard !self.controls.isVisible else {
              print("FAIL Escape")
              exit(1)
            }
            print("PASS Panel keeps its top edge, dismisses on focus loss and Escape")
            exit(0)
          }
        }
      }
    }
  }
}

/// Test the AppKit panel. Synthetic pointer events go only to this process.
final class MenuTest {
  let controller: Controller
  let previewOnly = CommandLine.arguments.contains("--live-preview")
  var live: Bool { previewOnly || CommandLine.arguments.contains("--live-modes") }
  let initial = Layout().description
  var requested: Mode?
  var position = 0
  var executed = 0
  var callback: ((Mode) -> Void)?
  let sequence: [Mode] = [.mirror, .extend, .laptop, .extend, .external, .extend]
  init(_ controller: Controller) { self.controller = controller }
  func later(_ delay: Double, _ work: @escaping () -> Void) {
    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
  }
  func fail(_ message: String) -> Never {
    print("FAIL", message)
    if live { try? controller.switcher.recover() }
    exit(1)
  }
  func start() {
    guard !live || (Layout().mode == .extend && openLid()) else {
      print("Start in Extend with lid open.")
      exit(2)
    }
    if previewOnly {
      later(0.6) { self.hiDPI() }
      return
    }
    if !live
      && (Layout().others.count != 1 || !openLid() || !controller.switcher.singleSupported
        || Layout().internalID == nil)
    {
      print("SKIP  Four modes need a MacBook and one external display.")
      exit(0)
    }
    callback = controller.dashboard.chooseMode
    controller.dashboard.chooseMode = { mode in
      guard mode == self.requested else { self.fail("Unexpected mode") }
      self.executed += 1
      if self.live { self.callback?(mode) }
    }
    later(0.5) { self.step() }
  }
  func step() {
    let sequence = live ? self.sequence : Mode.allCases + Mode.allCases
    if position == sequence.count {
      guard executed == sequence.count, Layout().description == initial else {
        fail("Layout mismatch")
      }
      if live {
        self.hiDPI()
      } else {
        print("PASS  All four inline rows activated by pointer and keyboard without display writes")
        exit(0)
      }
      return
    }
    let m = sequence[position]
    requested = m
    if !controller.controls.isVisible { controller.openControls() }
    later(0.38) {
      guard let view = self.controller.controls.contentViewController?.view,
        let window = view.window,
        self.controller.controls.isVisible
      else { self.fail("Menu hidden") }
      if self.live && self.controller.dashboard.mode != Layout().mode {
        self.fail("Wrong active mode")
      }
      if !self.live && self.position >= 4 {
        let keys = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4]
        let character = String(m.rawValue)
        let event = NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: [],
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
          context: nil, characters: character, charactersIgnoringModifiers: character,
          isARepeat: false, keyCode: UInt16(keys[m.rawValue - 1]))!
        NSApp.sendEvent(event)
      } else {
        let bottom = 7 + 11.5 + Double(4 - m.rawValue) * 23
        let point = view.convert(
          NSPoint(x: 80, y: view.isFlipped ? view.bounds.height - bottom : bottom), to: nil)
        for kind: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
          guard
            let ev = NSEvent.mouseEvent(
              with: kind, location: point, modifierFlags: [],
              timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
              context: nil, eventNumber: 1, clickCount: 1, pressure: 1)
          else { self.fail("Mouse event unavailable") }
          NSApp.postEvent(ev, atStart: false)
        }
      }
      self.later(self.live ? 1.45 : 0.22) {
        guard self.executed == self.position + 1 else { self.fail("Missed click on " + m.title) }
        guard !self.live || Layout().mode == m else {
          self.fail("Incorrect layout after " + m.title)
        }
        print("PASS  Inline", m.title)
        self.position += 1
        if self.live && (m == .laptop || m == .external) {
          guard self.controller.confirming else { self.fail("Missing confirmation") }
          if m == .external {
            self.controller.state.seconds = 1
            self.later(1.5) {
              guard !self.controller.confirming, Layout().description == self.initial else {
                self.fail("Timed recovery")
              }
              print("PASS  Timed recovery")
              self.step()
            }
            return
          }
          self.controller.keep()
        }
        self.step()
      }
    }
  }
  func hiDPI() {
    guard let id = Layout().others.first, let modes = Options(id), let alt = modes.alternate,
      alt.dimensions == modes.current.dimensions
    else {
      print("SKIP  No same-size HiDPI pair")
      exit(0)
    }
    controller.previewMode(id, alt)
    later(1.25) {
      guard self.controller.confirming, CGDisplayCopyDisplayMode(id)?.stamp == alt.stamp else {
        self.fail("HiDPI preview")
      }
      if let fresh = Options(id) {
        print("Pre-undo", Layout().description)
        print(
          "Same-size modes",
          fresh.all.filter { $0.dimensions == modes.current.dimensions }.map {
            ($0.stamp, $0.ioDisplayModeID)
          })
      }
      self.controller.cancelPrompt()
      self.later(1) {
        guard !self.controller.inProgress, !self.controller.confirming,
          Layout().description == self.initial
        else {
          print("Before", self.initial, "After", Layout().description)
          self.fail("HiDPI undo")
        }
        print("PASS  HiDPI preview and undo, extended layout restored")
        exit(0)
      }
    }
  }
}

extension Controller {
  /// Capture only a Lynx-owned window. A real composited window is required for glass.
  func captureOwnWindow() {
    let dark = !CommandLine.arguments.contains("--light")
    let open = CommandLine.arguments.contains("--colour")
    let keys = CommandLine.arguments.contains("--picker")
    NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    controls.appearance = NSApp.appearance
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
      if open { self.dashboard.expanded = self.dashboard.displays.last?.id }
      if keys { self.showPicker() } else { self.openControls() }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) {
        guard let window = (keys ? self.panel : self.controls.contentViewController?.view.window),
          window.isVisible, window.windowNumber > 0
        else { exit(1) }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        let file =
          keys
          ? "Switcher.png"
          : (open ? "Lynx-colour.png" : (dark ? "Lynx-dark.png" : "Lynx-light.png"))
        proc.arguments = ["-x", "-o", "-l", String(window.windowNumber), file]
        do {
          try proc.run()
          proc.waitUntilExit()
          exit(proc.terminationStatus)
        } catch {
          print(error)
          exit(1)
        }
      }
    }
  }
}

extension Controller {
  /// Drive the real AppKit menus. Events stay inside this process.
  func checkOutsideClick() {
    let screens = NSScreen.screens
    let before = Layout().description
    dashboard.changeMode = { _, _ in
      print("FAIL Unexpected mode selection")
      exit(1)
    }
    let work = screens.flatMap { screen in ["Refresh rate ", "Resolution "].map { (screen, $0) } }

    func click(_ p: NSPoint, in window: NSWindow) {
      for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let event = NSEvent.mouseEvent(
          with: kind, location: p, modifierFlags: [],
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
          context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        NSApp.postEvent(event, atStart: false)
      }
    }

    func findChoice(_ view: NSView, _ name: String) -> NSButton? {
      if let button = view as? NSButton, button.accessibilityLabel()?.hasPrefix(name) == true {
        return button
      }
      for child in view.subviews {
        if let found = findChoice(child, name) { return found }
      }
      return nil
    }

    var checked = 0
    func run(_ index: Int) {
      guard index < work.count else {
        guard Layout().description == before else {
          print("FAIL Layout changed")
          exit(1)
        }
        print("PASS", checked, "dropdowns dismissed without display changes")
        exit(0)
      }
      let (screen, prefix) = work[index]
      let clickPoint = NSPoint(x: screen.frame.maxX - 235, y: screen.frame.maxY - 9)
      let start = ProcessInfo.processInfo.systemUptime
      self.openControls(click: clickPoint)
      let ms = (ProcessInfo.processInfo.systemUptime - start) * 1000
      let window = self.controls
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
        guard window.isVisible, screen.visibleFrame.contains(window.frame), window.isKeyWindow,
          window.animationBehavior == .none, let view = window.contentView
        else {
          print("FAIL Panel placement or focus", screen.localizedName, window.frame)
          exit(1)
        }
        guard let button = findChoice(view, prefix) else {
          let expected = self.dashboard.displays.contains { display in
            guard display.connected, let modes = display.modes else { return false }
            return (prefix == "Resolution " ? modes.resolutions : modes.rates).count > 1
          }
          if expected {
            print("FAIL Missing dropdown", prefix)
            exit(1)
          }
          print("SKIP No selectable", prefix, "on this configuration")
          window.dismiss()
          run(index + 1)
          return
        }
        print(screen.localizedName, button.title, "panel open", String(format: "%.1f ms", ms))
        let point = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
        var observed = false
        let token = NotificationCenter.default.addObserver(
          forName: NSMenu.didBeginTrackingNotification,
          object: nil, queue: .main
        ) { note in
          guard let menu = note.object as? NSMenu,
            menu.item(withTitle: button.title) != nil
              || menu.items.contains(where: { $0.title.hasPrefix(button.title) })
          else { return }
          guard window.isVisible, menu.items.filter({ $0.state == .on }).count == 1 else {
            print("FAIL Menu lost its parent or selection")
            exit(1)
          }
          observed = true
          let timer = Timer(timeInterval: 0.10, repeats: false) { _ in
            click(NSPoint(x: -184, y: -92), in: window)
          }
          RunLoop.main.add(timer, forMode: .eventTracking)
        }
        click(point, in: window)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.47) {
          NotificationCenter.default.removeObserver(token)
          guard observed, !window.isVisible else {
            print("FAIL Outside click", prefix, observed)
            exit(1)
          }
          checked += 1
          run(index + 1)
        }
      }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) { run(0) }
    DispatchQueue.global().asyncAfter(deadline: .now() + Double(work.count) * 2 + 3) {
      print("FAIL Menu test timed out")
      exit(1)
    }
  }
}
