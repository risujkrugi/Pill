import AppKit
import SwiftUI

// MARK: - Palette & Shared Metrics

enum SettingsPalette {
  private static func gray(_ light: CGFloat, _ dark: CGFloat) -> NSColor {
    NSColor(name: nil) { appearance in
      let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
      return NSColor(calibratedWhite: isDark ? dark : light, alpha: 1)
    }
  }

  static let label = Color(nsColor: .labelColor)
  static let windowNS = gray(0.945, 0.168)
  static let sidebarBg = Color(nsColor: windowNS)
  static let contentBg = Color(nsColor: gray(0.97, 0.142))
  static let cardBg = Color(nsColor: gray(1, 0.196))
  static let trackBg = Color(nsColor: gray(0.91, 0.152))
  static let controlBg = Color(nsColor: gray(0.92, 0.246))
  static let controlHover = Color(nsColor: gray(0.89, 0.284))
  static let controlSelected = Color(nsColor: gray(1, 0.322))
  static let activeRow = Color(nsColor: gray(0.87, 0.228))
  static let dropdownBg = Color(nsColor: gray(0.985, 0.232))
  static let divider = label.opacity(0.085)

  // Unified wide & low-profile control dimensions
  static let controlWidth: CGFloat = 172
  static let controlHeight: CGFloat = 24
  static let controlRadius: CGFloat = 7
}

// MARK: - Tactile Motion

struct PressScaleStyle: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1.0)
      .opacity(configuration.isPressed ? 0.88 : 1.0)
      .animation(
        reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.70),
        value: configuration.isPressed
      )
  }
}

// MARK: - Low-Profile Colored Switch

struct MonoSwitch: View {
  @Binding var isOn: Bool
  @State private var hovered = false
  @State private var pressed = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    let trackColor: Color =
      isOn
      ? PillTheme.accent.opacity(hovered ? 0.96 : 0.86)
      : (hovered ? SettingsPalette.controlHover : SettingsPalette.controlBg)
    let thumbWidth: CGFloat = pressed && !reduceMotion ? 18 : 15

    Capsule(style: .continuous)
      .fill(trackColor)
      .frame(width: 38, height: 20)
      .overlay(alignment: isOn ? .trailing : .leading) {
        Capsule(style: .continuous)
          .fill(Color.white.opacity(isOn ? 1 : 0.86))
          .frame(width: thumbWidth, height: 15)
          .shadow(color: .black.opacity(0.20), radius: 1.5, y: 0.8)
          .padding(.horizontal, 2.5)
      }
      .scaleEffect(pressed && !reduceMotion ? 0.96 : 1.0)
      .animation(
        reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.74),
        value: isOn
      )
      .animation(
        reduceMotion ? nil : .spring(response: 0.18, dampingFraction: 0.72),
        value: pressed
      )
      .animation(.easeOut(duration: 0.14), value: hovered)
      .contentShape(Rectangle())
      .onHover { hovered = $0 }
      .gesture(
        DragGesture(minimumDistance: 0)
          .onChanged { _ in if !pressed { pressed = true } }
          .onEnded { value in
            pressed = false
            if abs(value.translation.width) > 5 {
              isOn = value.translation.width > 0
            } else {
              isOn.toggle()
            }
          }
      )
      .focusEffectDisabled()
      .accessibilityRepresentation { Toggle("Переключатель", isOn: $isOn) }
  }
}

// MARK: - Wide Low-Profile Button

struct FlatButton: View {
  let title: String
  var prominent: Bool = false
  var width: CGFloat? = SettingsPalette.controlWidth
  let action: () -> Void

  @State private var hovered = false

  var body: some View {
    Button(action: action) {
      Text(title)
        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
        .foregroundStyle(
          prominent
            ? .white
            : SettingsPalette.label.opacity(hovered ? 0.98 : 0.86)
        )
        .padding(.horizontal, 12)
        .frame(width: width, height: SettingsPalette.controlHeight)
        .background(
          prominent
            ? PillTheme.accent.opacity(hovered ? 0.96 : 0.86)
            : (hovered ? SettingsPalette.controlHover : SettingsPalette.controlBg),
          in: RoundedRectangle(cornerRadius: SettingsPalette.controlRadius, style: .continuous)
        )
    }
    .buttonStyle(PressScaleStyle())
    .focusEffectDisabled()
    .onHover { hovered = $0 }
    .animation(.easeOut(duration: 0.14), value: hovered)
  }
}

// MARK: - Wide Low-Profile Segmented Control

struct SegmentedPills<Value: Hashable>: View {
  let options: [(value: Value, label: String)]
  @Binding var selection: Value
  var width: CGFloat = SettingsPalette.controlWidth
  var onChange: ((Value) -> Void)? = nil

  @Namespace private var segNS
  @State private var hovered: Value?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    HStack(spacing: 2) {
      ForEach(Array(options.enumerated()), id: \.element.value) { _, item in
        let active = selection == item.value
        let isHover = hovered == item.value
        Button {
          guard selection != item.value else { return }
          withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.78)) {
            selection = item.value
          }
          onChange?(item.value)
        } label: {
          Text(item.label)
            .font(.system(size: 11, weight: active ? .semibold : .medium, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(SettingsPalette.label.opacity(active ? 0.98 : (isHover ? 0.82 : 0.56)))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
              if active {
                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                  .fill(SettingsPalette.controlSelected)
                  .shadow(color: .black.opacity(0.14), radius: 1.5, y: 0.8)
                  .matchedGeometryEffect(id: "segActive", in: segNS)
              } else if isHover {
                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                  .fill(SettingsPalette.label.opacity(0.04))
              }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .focusEffectDisabled()
        .onHover { inside in
          if inside { hovered = item.value } else if hovered == item.value { hovered = nil }
        }
      }
    }
    .padding(2)
    .frame(width: width, height: SettingsPalette.controlHeight)
    .background(
      SettingsPalette.trackBg,
      in: RoundedRectangle(cornerRadius: SettingsPalette.controlRadius, style: .continuous)
    )
    .animation(
      reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.78), value: selection)
  }
}

// MARK: - Filled Rounded Help Button

struct SettingsHelp: View {
  let text: String
  @State private var open = false
  @State private var hover = false

  var body: some View {
    Button {
      open.toggle()
    } label: {
      Image(systemName: "questionmark.circle.fill")
        .font(.system(size: 13, weight: .semibold, design: .rounded))
        .foregroundStyle(SettingsPalette.label.opacity(hover || open ? 0.82 : 0.30))
        .frame(width: 20, height: 20)
        .contentShape(Rectangle())
    }
    .buttonStyle(PressScaleStyle())
    .focusEffectDisabled()
    .onHover { hover = $0 }
    .animation(.easeOut(duration: 0.14), value: hover)
    .accessibilityLabel("Подробнее")
    .popover(isPresented: $open, arrowEdge: .bottom) {
      Text(text)
        .font(.system(size: 12))
        .foregroundStyle(SettingsPalette.label.opacity(0.88))
        .lineSpacing(3)
        .frame(width: 244, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(14)
        .background(SettingsPalette.dropdownBg)
    }
  }
}

// MARK: - Single-Row Wide Low-Profile Slider

struct WideSliderRow: View {
  let title: String
  @Binding var value: Double
  let range: ClosedRange<Double>
  let step: Double
  let label: String
  var sliderWidth: CGFloat = SettingsPalette.controlWidth

  @State private var dragging = false
  @State private var hovered = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var fraction: CGFloat {
    let span = range.upperBound - range.lowerBound
    guard span > 0 else { return 0 }
    return CGFloat(max(0, min(1, (value - range.lowerBound) / span)))
  }

  var body: some View {
    HStack(spacing: 10) {
      Text(title)
        .font(.system(size: 12.5, weight: .medium))
        .foregroundStyle(SettingsPalette.label.opacity(0.92))

      Spacer(minLength: 6)

      Text(label)
        .font(.system(size: 11, weight: .semibold, design: .rounded))
        .monospacedDigit()
        .foregroundStyle(SettingsPalette.label.opacity(dragging ? 0.94 : 0.48))
        .contentTransition(.numericText())
        .animation(reduceMotion ? nil : .snappy(duration: 0.16), value: label)

      GeometryReader { geo in
        let w = geo.size.width
        let inset: CGFloat = 4
        let usable = max(1, w - inset * 2)
        let fillW = max(6, inset * 2 + usable * fraction)

        ZStack(alignment: .leading) {
          RoundedRectangle(cornerRadius: SettingsPalette.controlRadius, style: .continuous)
            .fill(SettingsPalette.trackBg)

          RoundedRectangle(cornerRadius: SettingsPalette.controlRadius - 1.5, style: .continuous)
            .fill(
              LinearGradient(
                colors: [
                  PillTheme.accent.opacity(dragging || hovered ? 0.92 : 0.78),
                  PillTheme.accent.opacity(dragging || hovered ? 1.0 : 0.88),
                ],
                startPoint: .leading,
                endPoint: .trailing
              )
            )
            .frame(
              width: min(w - 3, max(8, fillW - 1.5)), height: SettingsPalette.controlHeight - 3
            )
            .padding(.leading, 1.5)

          Capsule(style: .continuous)
            .fill(Color.white.opacity(dragging || hovered ? 0.98 : 0.88))
            .frame(width: 3.5, height: dragging ? 14 : 11)
            .shadow(color: .black.opacity(0.25), radius: 1.5)
            .offset(x: min(w - 6.5, max(3, fillW - 5)))
        }
        .animation(
          reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.76), value: dragging
        )
        .animation(.easeOut(duration: 0.14), value: hovered)
        .animation(
          dragging || reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.82),
          value: fraction
        )
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .gesture(
          DragGesture(minimumDistance: 0)
            .onChanged { g in
              if !dragging { dragging = true }
              let pct = max(0, min(1, (g.location.x - inset) / usable))
              let raw = range.lowerBound + Double(pct) * (range.upperBound - range.lowerBound)
              let snapped = (raw / step).rounded() * step
              let next = max(range.lowerBound, min(range.upperBound, snapped))
              if abs(value - next) > 0.00001 { value = next }
            }
            .onEnded { _ in dragging = false }
        )
      }
      .frame(width: sliderWidth, height: SettingsPalette.controlHeight)
      .accessibilityRepresentation {
        Slider(value: $value, in: range, step: step) { Text(title) }.accessibilityValue(label)
      }
    }
    .padding(.vertical, 7.5)
  }
}

// MARK: - In-Place Self-Morphing Dropdown (No NSPanel, No Borders, No Checkmark)

@MainActor final class DropdownCoordinator: ObservableObject {
  static let shared = DropdownCoordinator()
  @Published var activeID: String?
  private var activeScreenRect: NSRect = .zero
  private var localMouseMonitor: Any?
  private var localKeyMonitor: Any?

  func toggle(_ id: String, screenRect: NSRect) {
    if activeID == id {
      closeAnimated()
    } else {
      activeScreenRect = screenRect
      installMonitors()
      withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
        activeID = id
      }
    }
  }

  func updateRect(_ rect: NSRect, for id: String) {
    if activeID == id { activeScreenRect = rect }
  }

  func closeAnimated() {
    guard activeID != nil else { return }
    removeMonitors()
    withAnimation(.spring(response: 0.25, dampingFraction: 0.82)) {
      activeID = nil
    }
  }

  func closeImmediate() {
    removeMonitors()
    activeID = nil
  }

  private func installMonitors() {
    removeMonitors()
    localMouseMonitor = NSEvent.addLocalMonitorForEvents(
      matching: [.leftMouseDown, .rightMouseDown]
    ) { [weak self] event in
      guard let self, self.activeID != nil else { return event }
      if let win = event.window {
        let pt = win.convertPoint(toScreen: event.locationInWindow)
        if !self.activeScreenRect.contains(pt) {
          self.closeAnimated()
        }
      } else {
        self.closeAnimated()
      }
      return event
    }
    localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      guard let self, self.activeID != nil else { return event }
      if event.keyCode == 53 {
        self.closeAnimated()
        return nil
      }
      return event
    }
  }

  private func removeMonitors() {
    if let m = localMouseMonitor {
      NSEvent.removeMonitor(m)
      localMouseMonitor = nil
    }
    if let m = localKeyMonitor {
      NSEvent.removeMonitor(m)
      localKeyMonitor = nil
    }
  }
}

private struct FrameReporter: NSViewRepresentable {
  let onFrame: (NSRect) -> Void
  func makeNSView(context: Context) -> NSView {
    let v = ProbeView()
    v.onFrame = onFrame
    return v
  }
  func updateNSView(_ nsView: NSView, context: Context) {
    (nsView as? ProbeView)?.onFrame = onFrame
    (nsView as? ProbeView)?.report()
  }
  final class ProbeView: NSView {
    var onFrame: ((NSRect) -> Void)?
    override func layout() {
      super.layout()
      report()
    }
    func report() {
      guard let win = window else { return }
      let rect = win.convertToScreen(convert(bounds, to: nil))
      DispatchQueue.main.async { [onFrame] in onFrame?(rect) }
    }
  }
}

struct SmoothDropdown<Value: Hashable>: View {
  let id: String
  let options: [(value: Value, label: String)]
  @Binding var selection: Value
  var width: CGFloat = SettingsPalette.controlWidth
  var onChange: ((Value) -> Void)? = nil

  @ObservedObject private var coordinator = DropdownCoordinator.shared
  @State private var hoveredHeader = false
  @State private var hoveredOption: Value?
  @State private var morphedScreenRect: NSRect = .zero
  @Namespace private var optNS
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var isOpen: Bool { coordinator.activeID == id }

  private var currentLabel: String {
    options.first(where: { $0.value == selection })?.label ?? ""
  }

  var body: some View {
    // Keep exact 172x24 footprint in layout while the element itself morphs downward on top.
    Color.clear
      .frame(width: width, height: SettingsPalette.controlHeight)
      .overlay(alignment: .topTrailing) {
        VStack(alignment: .leading, spacing: 0) {
          Button {
            coordinator.toggle(id, screenRect: morphedScreenRect)
          } label: {
            HStack(spacing: 6) {
              Text(currentLabel)
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .foregroundStyle(SettingsPalette.label.opacity(0.95))
                .lineLimit(1)
              Spacer(minLength: 4)
              Image(systemName: "chevron.down.circle.fill")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(
                  SettingsPalette.label.opacity(isOpen || hoveredHeader ? 0.88 : 0.52)
                )
                .rotationEffect(.degrees(isOpen ? 180 : 0))
            }
            .padding(.horizontal, 10)
            .frame(width: width, height: SettingsPalette.controlHeight)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .onHover { hoveredHeader = $0 }

          if isOpen {
            Rectangle()
              .fill(SettingsPalette.label.opacity(0.06))
              .frame(height: 1)
              .padding(.horizontal, 6)
              .padding(.bottom, 3)

            dropdownItems
              .padding(.horizontal, 3)
              .padding(.bottom, 4)
              .transition(
                .opacity.combined(
                  with: .scale(scale: 0.96, anchor: .top)
                )
              )
          }
        }
        .frame(width: width)
        .background(
          RoundedRectangle(
            cornerRadius: isOpen ? 10 : SettingsPalette.controlRadius,
            style: .continuous
          )
          .fill(
            isOpen
              ? SettingsPalette.dropdownBg
              : (hoveredHeader ? SettingsPalette.controlHover : SettingsPalette.controlBg)
          )
          .shadow(
            color: .black.opacity(isOpen ? 0.42 : 0),
            radius: isOpen ? 14 : 0,
            y: isOpen ? 6 : 0
          )
        )
        .clipShape(
          RoundedRectangle(
            cornerRadius: isOpen ? 10 : SettingsPalette.controlRadius,
            style: .continuous
          )
        )
        .background(
          FrameReporter { rect in
            morphedScreenRect = rect
            coordinator.updateRect(rect, for: id)
          }
        )
        .animation(
          reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.78),
          value: isOpen
        )
      }
      .zIndex(isOpen ? 500 : 0)
      .focusEffectDisabled()
  }

  @ViewBuilder
  private var dropdownItems: some View {
    let list = VStack(alignment: .leading, spacing: 2) {
      ForEach(Array(options.enumerated()), id: \.element.value) { _, item in
        let isSelected = item.value == selection
        let isHover = hoveredOption == item.value
        Button {
          selection = item.value
          onChange?(item.value)
          coordinator.closeAnimated()
        } label: {
          Text(item.label)
            .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium, design: .rounded))
            .foregroundStyle(
              isSelected ? .white : SettingsPalette.label.opacity(isHover ? 0.96 : 0.76)
            )
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 23, maxHeight: 23, alignment: .leading)
            .background {
              if isSelected {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                  .fill(PillTheme.accent.opacity(0.82))
                  .matchedGeometryEffect(id: "selOpt", in: optNS)
              } else if isHover {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                  .fill(SettingsPalette.label.opacity(0.08))
              }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
          withAnimation(.easeOut(duration: 0.12)) {
            if inside {
              hoveredOption = item.value
            } else if hoveredOption == item.value {
              hoveredOption = nil
            }
          }
        }
      }
    }

    if options.count > 7 {
      ScrollView {
        list
      }
      .scrollIndicators(.hidden)
      .frame(height: 184)
    } else {
      list
    }
  }
}

struct StreamQuality: View {
  let host: Host
  var width = SettingsPalette.controlWidth
  @AppStorage("streamResolution") private var resolution = "480p"

  var body: some View {
    SegmentedPills(
      options: [("480p", "480p"), ("720p", "720p")],
      selection: $resolution, width: width
    ) { host.setStreamResolution($0) }
  }
}

struct StreamVolume: View {
  @ObservedObject var sound: StreamSound
  var width = SettingsPalette.controlWidth

  var body: some View {
    WideSliderRow(
      title: "Громкость",
      value: Binding(get: { sound.volume * 100 }, set: { sound.volume = $0 / 100 }),
      range: 0...100, step: 5, label: "\(Int((sound.volume * 100).rounded()))%",
      sliderWidth: width)
  }
}
