import Cocoa
import SwiftUI

/// Keep one glass surface ready between clicks, without a second popover background.
final class ControlsPanel: Panel {
  private var anchor: NSPoint?
  private var preferredSize = NSSize.zero

  func prepare(_ model: Dashboard) {
    let root = DashboardView(model: model)
      .onGeometryChange(for: CGSize.self) {
        $0.size
      } action: { [weak self] size in
        self?.resize(to: size)
      }
    let host = NSHostingController(rootView: root)
    host.sizingOptions = []
    contentViewController = host
    let size = host.sizeThatFits(in: CGSize(width: Paper.width, height: 3000))
    resize(to: size)
    setContentSize(preferredSize)
    host.view.layoutSubtreeIfNeeded()
  }

  private func resize(to size: NSSize) {
    guard size.height.isFinite, size.height > 0 else { return }
    let rounded = NSSize(width: Paper.width, height: ceil(size.height))
    guard preferredSize != rounded else { return }
    preferredSize = rounded
    guard let anchor else { return }
    setFrameTopAnchored(at: anchor)
  }

  private func setFrameTopAnchored(at point: NSPoint) {
    let origin = NSPoint(x: point.x, y: point.y - preferredSize.height)
    setFrame(NSRect(origin: origin, size: preferredSize), display: true, animate: false)
    invalidateShadow()
  }

  static func position(screen: NSRect, visible: NSRect, safeTop: CGFloat, iconX: CGFloat) -> NSPoint
  {
    let left = min(visible.maxX - Paper.width - 6, max(visible.minX + 6, iconX - Paper.width / 2))
    let top = min(visible.maxY, screen.maxY - safeTop)
    return NSPoint(x: left.rounded(), y: (top - 5).rounded())
  }

  func present(on screen: NSScreen, iconX: CGFloat) {
    let point = Self.position(
      screen: screen.frame, visible: screen.visibleFrame,
      safeTop: max(screen.safeAreaInsets.top, NSStatusBar.system.thickness), iconX: iconX)
    anchor = point
    setFrameTopAnchored(at: point)
    makeKeyAndOrderFront(nil)
  }

  func dismiss() {
    guard anchor != nil else { return }
    anchor = nil
    orderOut(nil)
  }

  override func cancelOperation(_ sender: Any?) { dismiss() }

  override func resignKey() {
    super.resignKey()
    dismiss()
  }
}

/// NSMenu consumes the click that cancels tracking. Close the panel in that
/// same interaction, even when the previously focused app remains active.
struct DisplayChoice: NSViewRepresentable {
  let title: String
  let accessibilityTitle: String
  let options: [(name: String, mode: CGDisplayMode)]
  let selected: String
  let choose: (CGDisplayMode) -> Void

  func makeCoordinator() -> Coordinator { Coordinator(self) }

  func makeNSView(context: Context) -> NSButton {
    let button = NSButton(
      title: title, target: context.coordinator, action: #selector(Coordinator.open(_:)))
    button.isBordered = false
    button.font = .systemFont(ofSize: 11)
    button.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
      .withSymbolConfiguration(.init(pointSize: 8.5, weight: .semibold))
    button.imagePosition = .imageLeading
    button.controlSize = .small
    return button
  }

  func updateNSView(_ button: NSButton, context: Context) {
    context.coordinator.choice = self
    let ink: NSColor = context.environment.colorScheme == .dark ? .white : .black
    button.contentTintColor = ink.withAlphaComponent(0.79)
    if button.title != title { button.title = title }
    button.setAccessibilityLabel(accessibilityTitle)
    button.setAccessibilityRole(.popUpButton)
  }

  @MainActor final class Coordinator: NSObject {
    var choice: DisplayChoice
    init(_ choice: DisplayChoice) { self.choice = choice }

    @objc func open(_ button: NSButton) {
      guard let panel = button.window as? ControlsPanel else { return }
      let menu = NSMenu()
      let snapshot = choice
      for option in snapshot.options {
        let item = menu.addItem(
          withTitle: option.name, action: #selector(pick(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = option.mode.stamp
        item.state = option.mode.stamp == snapshot.selected ? .on : .off
      }
      let y = button.isFlipped ? button.bounds.maxY + 3 : button.bounds.minY - 3
      if !menu.popUp(positioning: nil, at: NSPoint(x: 0, y: y), in: button) {
        panel.dismiss()
      }
    }

    @objc private func pick(_ item: NSMenuItem) {
      guard let stamp = item.representedObject as? String,
        let option = choice.options.first(where: { $0.mode.stamp == stamp })
      else { return }
      choice.choose(option.mode)
    }
  }
}
