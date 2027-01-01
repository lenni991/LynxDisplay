import Cocoa
import SwiftUI

enum Paper {
  static let width: CGFloat = 268
  static func surface(_ dark: Bool) -> Color {
    dark ? Color(red: 0.14, green: 0.15, blue: 0.17) : Color(red: 0.97, green: 0.975, blue: 0.99)
  }
  static func ink(_ dark: Bool) -> Color { Color.primary.opacity(dark ? 0.79 : 0.75) }
}

/// Use one material per panel, allowing the system to adapt to the desktop behind it.
struct LynxSurface: ViewModifier {
  @Environment(\.accessibilityReduceTransparency) var solid
  @Environment(\.colorScheme) var scheme
  var radius: CGFloat
  @ViewBuilder func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    if solid {
      content.background(Paper.surface(scheme == .dark), in: shape)
    } else if #available(macOS 26.0, *) {
      content.glassEffect(.regular, in: shape)
    } else {
      content.background(.regularMaterial, in: shape)
        .overlay(shape.strokeBorder(.primary.opacity(0.12), lineWidth: 0.6))
    }
  }
}

struct DashboardView: View {
  @ObservedObject var model: Dashboard
  var body: some View {
    VStack(spacing: 0) {
      if model.displays.isEmpty { Text("Waiting for a display…").font(.system(size: 11)).padding() }
      let content = VStack(spacing: 0) {
        ForEach(model.displays) { display in
          if display.id != model.displays.first?.id { Divider().padding(.horizontal, 12) }
          MonitorSection(display: display, model: model)
        }
      }
      if model.displays.count > 2 { ScrollView { content }.frame(height: 215) } else { content }
      Divider().padding(.horizontal, 10)
      InlineModes(model: model)
    }
    .frame(width: Paper.width)
    .fixedSize(horizontal: false, vertical: true)
    .modifier(LynxSurface(radius: 17))
  }
}
struct InlineModes: View {
  @Environment(\.accessibilityReduceMotion) var reduce
  @ObservedObject var model: Dashboard

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 6) {
        Text("Display modes").font(.system(size: 11, weight: .semibold))
        Text(model.keyText).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
        Spacer()
        Button {
          model.settingsMenu?()
        } label: {
          Image(systemName: "gearshape").font(.system(size: 12, weight: .medium)).frame(
            width: 24, height: 24
          )
          .contentShape(Rectangle())
        }.buttonStyle(.plain).help("Lynx settings").accessibilityLabel("Lynx settings")
      }.padding(.leading, 8).padding(.trailing, 1).frame(height: 25)
      ForEach(Mode.allCases, id: \.rawValue) { mode in
        let selected = model.mode == mode
        let enabled = model.modeAvailability.contains(mode)
        let hover = model.hoverMode == mode
        let label = mode == .external ? "\(model.externalName) only" : mode.title
        Button {
          model.chooseMode?(mode)
        } label: {
          HStack(spacing: 7) {
            Image(systemName: mode.symbol).font(.system(size: 12, weight: .medium)).frame(width: 17)
              .foregroundStyle(selected ? Color.accentColor : Color.primary.opacity(0.86))
            Text(label).font(.system(size: 11.5, weight: selected ? .semibold : .regular))
              .lineLimit(1)
            Spacer(minLength: 2)
            if selected {
              Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(
                Color.accentColor)
            }
            Text(String(mode.rawValue)).font(.system(size: 10.5, weight: .medium)).monospacedDigit()
              .foregroundStyle(.secondary).frame(width: 12)
          }.padding(.horizontal, 8).frame(height: 23)
            .contentShape(Rectangle())
            .background(
              selected
                ? Color.accentColor.opacity(hover ? 0.21 : 0.135)
                : .primary.opacity(hover && enabled ? 0.085 : 0),
              in: RoundedRectangle(cornerRadius: 7)
            )
            .animation(reduce ? nil : .easeOut(duration: 0.11), value: hover)
        }.buttonStyle(.plain)
          .disabled(!enabled && !selected)
          .keyboardShortcut(KeyEquivalent(Character(String(mode.rawValue))), modifiers: [])
          .accessibilityLabel(label + (selected ? ", current" : ""))
          .help(enabled ? "Switch to " + label : "Open the lid and connect one external monitor")
          .onHover { inside in
            if inside { model.hoverMode = mode } else if hover { model.hoverMode = nil }
          }
      }
    }.padding(.horizontal, 6).padding(.top, 1).padding(.bottom, 7)
  }
}
private struct MonitorSection: View {
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceMotion) private var reduced
  @ObservedObject var display: DisplayControl
  @ObservedObject var model: Dashboard
  var colourOpen: Bool { model.expanded == display.id }
  var muted: Color { Paper.ink(scheme == .dark) }

  func choose(_ mode: CGDisplayMode) {
    guard mode.stamp != display.modes?.current.stamp else { return }
    model.changeMode?(display.id, mode)
  }
  func rateName(_ mode: CGDisplayMode) -> String {
    display.laptop && abs(mode.refreshRate - 120) < 0.1 ? "ProMotion" : mode.frequency
  }
  @ViewBuilder func choice(_ options: Options, rate: Bool = false) -> some View {
    let list = rate ? options.rates : options.resolutions
    let title = rate ? rateName(options.current) : options.current.dimensions
    if list.count < 2 || !display.connected {
      Text(title).foregroundStyle(muted)
    } else {
      Menu {
        ForEach(list, id: \.stamp) { item in
          let name =
            rate ? rateName(item) : item.dimensions + (item.highDensity ? "  ·  HiDPI" : "")
          Button {
            choose(item)
          } label: {
            if item.stamp == options.current.stamp {
              Label(name, systemImage: "checkmark")
            } else {
              Text(name)
            }
          }
        }
      } label: {
        HStack(spacing: 4) {
          Text(title)
          Image(systemName: "chevron.down").font(.system(size: 8.5, weight: .semibold))
        }
      }.menuStyle(.borderlessButton).menuIndicator(.hidden).controlSize(.small).fixedSize()
        .tint(muted)
        .accessibilityLabel((rate ? "Refresh rate " : "Resolution ") + title)
    }
  }
  func percent(_ amount: Double) -> some View {
    Text("\(Int(amount.rounded()))%").font(.system(size: 11, weight: .medium)).monospacedDigit()
      .frame(width: 34, alignment: .trailing)
  }
  var heading: some View {
    HStack(spacing: 6) {
      Image(systemName: display.laptop ? "laptopcomputer" : "display")
        .font(.system(size: 13, weight: .medium)).frame(width: 16)
      Text(display.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
      Spacer(minLength: 4)
      if let options = display.modes {
        Toggle(
          "HiDPI",
          isOn: Binding(
            get: { options.current.highDensity },
            set: { _ in
              if let alt = options.alternate { choose(alt) }
            })
        ).toggleStyle(.checkbox).controlSize(.mini).font(.system(size: 11))
          .fixedSize().disabled(options.alternate == nil || !display.connected)
          .help(
            options.alternate.map { "Switch to " + $0.dimensions + " at " + $0.frequency }
              ?? "No matching mode")
      }
    }.frame(height: 19)
  }
  var backlight: some View {
    HStack(spacing: 4) {
      Image(systemName: "sun.max").font(.system(size: 12)).foregroundStyle(muted).frame(width: 16)
      if let level = display.light {
        LevelControl(
          title: display.name + " brightness", limits: 1...100, value: level,
          update: display.setLight, edit: display.editLight
        )
        .frame(maxWidth: .infinity).frame(height: 20)
        .help(display.laptop ? "Brightness" : "Monitor brightness via DDC/CI")
        percent(level)
      } else {
        Text(display.reading ? "Reading brightness…" : "Brightness unavailable").font(
          .system(size: 11)
        ).foregroundStyle(muted)
        Spacer()
        if !display.reading { Button("Retry") { display.refresh() }.controlSize(.small) }
      }
    }.frame(height: 20)
  }
  var options: some View {
    HStack(spacing: 7) {
      if let modes = display.modes {
        choice(modes)
        Divider().frame(height: 10)
        choice(modes, rate: true)
      }
      Spacer(minLength: 2)
      if display.saturation != nil {
        Button {
          withAnimation(reduced ? nil : .easeInOut(duration: 0.16)) {
            model.expanded = colourOpen ? nil : display.id
          }
        } label: {
          HStack(spacing: 4) {
            Text("Colour")
            Image(systemName: colourOpen ? "chevron.up" : "chevron.down").font(
              .system(size: 9, weight: .medium))
          }.foregroundStyle(muted)
        }.buttonStyle(.plain).help("Saturation")
      }
    }.font(.system(size: 11)).frame(height: 18).padding(.leading, 21)
  }
  @ViewBuilder var colour: some View {
    if colourOpen, let level = display.saturation {
      VStack(spacing: 4) {
        HStack {
          Text("Saturation").font(.system(size: 11, weight: .medium))
          Spacer()
          Button("Reset") {
            display.saturation = display.baseColour
            display.applyColour()
          }.buttonStyle(.plain).underline().font(.system(size: 11))
        }
        HStack(spacing: 6) {
          Image(systemName: "circle.lefthalf.filled").frame(width: 16).foregroundStyle(muted)
          LevelControl(
            title: display.name + " saturation", limits: display.isProfile ? 80...125 : 0...100,
            value: level, step: display.isProfile ? 5 : 1, update: { display.saturation = $0 },
            edit: { flag in
              display.inUse = flag
              if !flag { display.applyColour() }
            }
          ).frame(maxWidth: .infinity).frame(height: 20)
          percent(level)
        }
        if display.isProfile {
          Text("Reset restores the original colour profile.").foregroundStyle(muted).font(
            .system(size: 11)
          )
          .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 21)
        }
      }.padding(.top, 6)
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      heading
      backlight
      options
      colour
      if let error = display.warning {
        Label(error, systemImage: "exclamationmark.triangle").font(.caption).fixedSize(
          horizontal: false, vertical: true)
      }
    }.padding(.horizontal, 13).padding(.vertical, 7)
  }
}
