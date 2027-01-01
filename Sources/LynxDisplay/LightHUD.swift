import AppKit
import SwiftUI

private final class LightMeter: ObservableObject {
  @Published var level: Double = 50
  @Published var message: String?
}

private struct MeterView: View {
  @ObservedObject var meter: LightMeter
  @Environment(\.accessibilityReduceMotion) var reduceMotion
  @Environment(\.colorScheme) var scheme
  private var fill: Color { scheme == .dark ? .white : .black }
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("Display").font(.system(size: 12.5, weight: .semibold))
        .frame(height: 16).padding(.leading, 2)
      if let message = meter.message {
        Text(message).font(.system(size: 12)).padding(.leading, 2).frame(height: 21)
      } else {
        HStack(spacing: 7) {
          Image(systemName: "sun.min.fill").font(.system(size: 11.5)).frame(width: 14)
          GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .leading) {
              Capsule().fill(fill.opacity(0.19))
              Capsule().fill(fill)
                .frame(width: width * meter.level / 100)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.065), value: meter.level)
            }.frame(height: 5).offset(y: 8)
            HStack(spacing: 0) {
              ForEach(0..<17, id: \.self) { slot in
                if slot > 0 { Spacer(minLength: 0) }
                Circle().fill(fill.opacity(0.45)).frame(width: 2, height: 2)
              }
            }.padding(.horizontal, 1).offset(y: 17)
          }.frame(height: 21)
          Image(systemName: "sun.max.fill").font(.system(size: 13)).frame(width: 15)
        }
      }
    }.padding(.horizontal, 14)
      .frame(width: LightHUD.size.width, height: LightHUD.size.height)
      .modifier(LynxSurface(radius: 23))
  }
}

final class LightHUD {
  static let size = NSSize(width: 292, height: 64)
  private let meter = LightMeter()
  weak var anchor: NSStatusBarButton?
  private lazy var panel: NSPanel = {
    let p = NSPanel(
      contentRect: NSRect(origin: .zero, size: Self.size),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    p.level = .popUpMenu
    p.ignoresMouseEvents = true
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
    p.hidesOnDeactivate = false
    p.isOpaque = false
    p.backgroundColor = .clear
    p.isReleasedWhenClosed = false
    p.animationBehavior = .none
    p.hasShadow = true
    p.contentView = NSHostingView(rootView: MeterView(meter: meter))
    return p
  }()
  private var pending: DispatchWorkItem?
  private var generation = 0
  private(set) var target: DID?
  var visible: Bool { panel.isVisible }
  var frame: NSRect { panel.frame }
  // macOS reports a single status-item window even when a menu bar appears
  // on multiple displays. Project its trailing inset onto the target screen.
  static func placement(frame: NSRect, visible: NSRect, safeTop: CGFloat, anchorInset: CGFloat?)
    -> NSRect
  {
    let inset =
      anchorInset.flatMap { ($0.isFinite && $0 > 0 && $0 < frame.width) ? $0 : nil }
      ?? (size.width / 2 + 14)
    let x = min(
      visible.maxX - size.width - 8, max(visible.minX + 8, frame.maxX - inset - size.width / 2))
    let top = min(frame.maxY - safeTop, visible.maxY)
    return NSRect(origin: NSPoint(x: x.rounded(), y: (top - size.height - 9).rounded()), size: size)
  }
  func placement(on screen: NSScreen) -> NSRect {
    var trailing: CGFloat?
    if let button = anchor, let window = button.window, let host = window.screen, window.isVisible {
      let rect = window.convertToScreen(button.convert(button.bounds, to: nil))
      if rect.width > 0 && host.frame.intersects(rect) { trailing = host.frame.maxX - rect.midX }
    }
    return Self.placement(
      frame: screen.frame, visible: screen.visibleFrame, safeTop: screen.safeAreaInsets.top,
      anchorInset: trailing)
  }
  func show(_ id: DID, level: Double?, message: String? = nil) {
    guard let screen = NSScreen.screens.first(where: { $0.lynxID == id }) else {
      hide()
      return
    }
    pending?.cancel()
    generation += 1
    let token = generation
    meter.message = message
    let entering = target != id || !panel.isVisible
    if let level, level.isFinite {
      var transaction = Transaction()
      transaction.disablesAnimations = entering
      withTransaction(transaction) { meter.level = max(0, min(level, 100)) }
    }
    let destination = placement(on: screen)
    if panel.frame != destination { panel.setFrame(destination, display: false) }
    target = id
    panel.alphaValue = 1
    if !panel.isVisible { panel.orderFrontRegardless() }
    let work = DispatchWorkItem { [weak self] in
      guard let self, token == self.generation else { return }
      if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
        self.hide()
        return
      }
      NSAnimationContext.runAnimationGroup { context in
        context.duration = 0.16
        self.panel.animator().alphaValue = 0
      } completionHandler: {
        if self.generation == token {
          self.hide()
        } else if self.target != nil {
          self.panel.alphaValue = 1
        }
      }
    }
    pending = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.85, execute: work)
  }
  func hide() {
    generation += 1
    target = nil
    pending?.cancel()
    if panel.isVisible { panel.orderOut(nil) }
  }
}
