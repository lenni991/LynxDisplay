import Carbon.HIToolbox
import Cocoa
import SwiftUI

final class Panel: NSPanel {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }
  var keyAction: ((NSEvent) -> Bool)?
  override func sendEvent(_ event: NSEvent) {
    if event.type == .keyDown, keyAction?(event) == true { return }
    super.sendEvent(event)
  }
  init() {
    super.init(
      contentRect: NSRect(x: 0, y: 0, width: 352, height: 330),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    isReleasedWhenClosed = false
    level = .popUpMenu
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
    isOpaque = false
    backgroundColor = .clear
    hasShadow = true
    hidesOnDeactivate = false
    isFloatingPanel = true
    becomesKeyOnlyIfNeeded = false
    animationBehavior = .none
    setAccessibilityLabel("LynxDisplay")
  }
  func show<V: View>(_ root: V, on screen: NSScreen?) {
    let hosting = NSHostingView(rootView: root)
    contentView = hosting
    let size = hosting.fittingSize
    let area = (screen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? frame
    setFrame(
      NSRect(
        x: (area.midX - size.width / 2).rounded(), y: (area.midY - size.height / 2).rounded(),
        width: size.width, height: size.height), display: true)
    makeKeyAndOrderFront(nil)
    invalidateShadow()
  }
}
private struct Surface<Content: View>: View {
  @ViewBuilder var content: () -> Content
  var body: some View {
    VStack(alignment: .leading, spacing: 0, content: content)
      .padding(7).frame(width: Paper.width)
      .modifier(LynxSurface(radius: 16))
  }
}
final class PickerState: ObservableObject {
  @Published var selected = 3
  @Published var seconds = 15
  @Published var hover: Int?
  var current: Mode? = .extend
  var external = "External"
  var preview: String?
  var shortcut = "⌃⌥P"
  func move(_ by: Int) { selected = ((selected - 1 + by + 4) % 4) + 1 }
}
struct Picker: View {
  @ObservedObject var state: PickerState
  let action: (Mode) -> Void
  let settings: () -> Void

  func detail(_ mode: Mode) -> String {
    switch mode {
    case .laptop: return "Use the built-in screen"
    case .mirror: return "Show the same thing on both screens"
    case .extend: return "Move windows between screens"
    case .external:
      return
        "Use \(state.external == "External" ? "the monitor" : state.external) with the lid open"
    }
  }
  @Environment(\.colorScheme) private var scheme
  @ViewBuilder func row(_ mode: Mode) -> some View {
    let i = mode.rawValue
    let selected = state.selected == i
    let current = state.current == mode
    let title = mode == .external ? "\(state.external) only" : mode.title
    Button {
      action(mode)
    } label: {
      HStack(spacing: 10) {
        Image(systemName: mode.symbol).font(.system(size: 13)).frame(width: 20)
        Text(title).font(.system(size: 11.5, weight: current ? .semibold : .regular)).lineLimit(1)
        Spacer(minLength: 4)
        if current { Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)) }
        Text("\(i)").font(.system(size: 11)).monospacedDigit().frame(width: 12)
          .foregroundStyle(Paper.ink(scheme == .dark))
      }.padding(.horizontal, 7).frame(height: 27).contentShape(Rectangle())
        .background(
          .primary.opacity(selected ? 0.12 : (state.hover == i ? 0.06 : 0)),
          in: RoundedRectangle(cornerRadius: 7)
        )
        .overlay(alignment: .leading) {
          if selected { Rectangle().frame(width: 2, height: 17).padding(.leading, 1) }
        }
    }.buttonStyle(.plain)
      .help(detail(mode)).accessibilityLabel(title + (current ? ", current" : ""))
      .accessibilityHint(detail(mode))
      .onHover { inside in
        if inside { state.hover = i } else if state.hover == i { state.hover = nil }
      }
  }
  var body: some View {
    Surface {
      HStack {
        Text("Display modes").font(.system(size: 11, weight: .semibold))
        Spacer()
        Text(state.shortcut).font(.system(size: 11))
      }.foregroundStyle(Paper.ink(scheme == .dark)).padding(.horizontal, 7).frame(height: 23)
      Divider().padding(.bottom, 5)
      ForEach(Mode.allCases, id: \.rawValue) { mode in row(mode) }
      Divider().padding(.vertical, 5)
      HStack {
        Button("Display Settings…", action: settings).buttonStyle(.plain)
        Spacer()
        Text("↑ ↓   Select      ↩   Apply").foregroundStyle(Paper.ink(scheme == .dark))
      }.font(.system(size: 10.5)).padding(.horizontal, 5).frame(height: 20)
    }
  }
}
struct KeepPanel: View {
  @ObservedObject var state: PickerState
  let keep: () -> Void
  let revert: () -> Void
  var body: some View {
    Surface {
      VStack(alignment: .leading, spacing: 10) {
        Text("Keep this display mode?").font(.headline)
        if let spec = state.preview { Text(spec).font(.system(size: 13, weight: .medium)) }
        Text("Reverting in \(state.seconds) seconds.").monospacedDigit().foregroundStyle(.secondary)
        HStack {
          Button("Undo  ⎋", action: revert).buttonStyle(.bordered)
          Spacer()
          Button("Keep  ↩", action: keep).buttonStyle(.borderedProminent)
        }.padding(.top, 5)
      }.padding(10)
    }
  }
}
