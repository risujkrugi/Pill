import SwiftUI

struct StripClockLabel: View {
  @ObservedObject var p: Player

  var body: some View {
    Group {
      if let preview = p.preview {
        label(ms: preview)
      } else if p.playing && p.stripVisible && p.presentation == .strip {
        TimelineView(.periodic(from: .now, by: 1.0)) { _ in
          label(ms: max(0, min(p.duration, p.timeline.value())))
        }
      } else {
        label(ms: max(0, min(p.duration, p.position)))
      }
    }
  }

  private func label(ms: Int) -> some View {
    Text(clock(ms) + " / " + clock(p.duration))
      .font(.system(size: 10))
      .monospacedDigit()
      .foregroundStyle(.white.opacity(0.78))
      .fixedSize()
  }
}

enum StripProgressStyle: String, CaseIterable {
  case line
  case always
  case fill
  case glow
  case off

  var title: String {
    switch self {
    case .line: "При наведении"
    case .always: "Всегда"
    case .fill: "Заливка фона"
    case .glow: "Свечение"
    case .off: "Выкл"
    }
  }
}

enum StripProgressColor: String, CaseIterable {
  case system
  case cover
  case white
  case muted

  var title: String {
    switch self {
    case .system: "Системный"
    case .cover: "Цвет обложки"
    case .white: "Белый"
    case .muted: "Приглушённый"
    }
  }
}

struct StripProgressLayer: View {
  @ObservedObject var p: Player
  let stripHovered: Bool
  @Binding var isScrubbing: Bool
  var topRadius: CGFloat = Strip.radius
  var bottomRadius: CGFloat = Strip.radius
  @AppStorage("stripProgressStyle") private var styleRaw = StripProgressStyle.line.rawValue
  @AppStorage("stripProgressColor") private var colorRaw = StripProgressColor.system.rawValue
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    let style = StripProgressStyle(rawValue: styleRaw) ?? .line
    let colorMode = StripProgressColor(rawValue: colorRaw) ?? .system
    let running = p.playing && p.stripVisible && p.presentation == .strip && p.preview == nil
    let ms = p.preview ?? (running ? p.timeline.value() : p.position)
    let fraction = p.duration > 0 ? min(1, max(0, CGFloat(ms) / CGFloat(p.duration))) : 0
    let emphasized = p.active || stripHovered || isScrubbing
    let showLine =
      p.duration > 0
      && (style == .always || style == .glow || (style == .line && emphasized))
    let showFill = p.duration > 0 && style != .off
    let baseLineH: CGFloat = style == .glow ? 2.0 : 1.5
    let lineHeight: CGFloat = showLine ? (isScrubbing ? max(2.5, baseLineH) : baseLineH) : 0

    let (fillTint, lineStart, lineEnd, shadowAlpha): (NSColor, NSColor, NSColor, Float) = {
      switch colorMode {
      case .system:
        let base = NSColor(PillTheme.accent)
        return (base, base.withAlphaComponent(0.88), .white.withAlphaComponent(0.95), 0.35)
      case .cover:
        let base = NSColor(p.ambientColor)
        return (base, base.withAlphaComponent(0.90), .white.withAlphaComponent(0.92), 0.38)
      case .white:
        return (.white, .white.withAlphaComponent(0.75), .white.withAlphaComponent(0.98), 0.42)
      case .muted:
        return (.white, .white.withAlphaComponent(0.42), .white.withAlphaComponent(0.62), 0.14)
      }
    }()

    GeometryReader { geo in
      ProgressFill(
        fraction: fraction,
        remaining: running && !reduceMotion && !isScrubbing
          ? Double(p.duration - ms) / 1000 : 0,
        fillTint: fillTint,
        fillAlpha: style == .fill ? 0.18 : (style == .glow ? 0.14 : (showFill ? 0.10 : 0)),
        lineStart: lineStart,
        lineEnd: lineEnd,
        lineHeight: lineHeight,
        shadowAlpha: style == .glow ? min(0.75, shadowAlpha * 1.8) : shadowAlpha,
        shadowRadius: style == .glow ? 4.5 : 2
      )
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .allowsHitTesting(false)
      .overlay(alignment: .bottom) {
        if p.active && p.duration > 0 && p.current != nil {
          Color.clear
            .frame(height: 8)
            .contentShape(Rectangle())
            .gesture(
              DragGesture(minimumDistance: 0)
                .onChanged { value in
                  isScrubbing = true
                  let frac = max(0, min(1, value.location.x / max(geo.size.width, 1)))
                  p.preview = Int(frac * Double(p.duration))
                }
                .onEnded { value in
                  let frac = max(0, min(1, value.location.x / max(geo.size.width, 1)))
                  isScrubbing = false
                  p.seek(toFraction: Double(frac))
                  p.preview = nil
                }
            )
            .padding(.trailing, Strip.controlsWidth + 4)
            .help("Перемотка")
        }
      }
    }
    .clipShape(
      UnevenRoundedRectangle(
        topLeadingRadius: topRadius, bottomLeadingRadius: bottomRadius,
        bottomTrailingRadius: bottomRadius, topTrailingRadius: topRadius, style: .continuous)
    )
  }
}

// Animate only the two gradient layers between Spotify updates. SwiftUI doesn't need
// to lay out the strip every frame. On pause or seek the model value wins immediately.
private struct ProgressFill: NSViewRepresentable {
  let fraction: CGFloat
  let remaining: TimeInterval
  let fillTint: NSColor
  let fillAlpha: CGFloat
  let lineStart: NSColor
  let lineEnd: NSColor
  let lineHeight: CGFloat
  let shadowAlpha: Float
  let shadowRadius: CGFloat

  final class ProgressView: NSView {
    let fill = CAGradientLayer()
    let line = CAGradientLayer()
    var lineHeight: CGFloat = 0

    override func layout() {
      super.layout()
      resizeLayers()
    }

    func resizeLayers() {
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      defer { CATransaction.commit() }
      // Use the live view bounds, never the transformed frame or the target strip width.
      fill.bounds = CGRect(origin: .zero, size: bounds.size)
      line.bounds = CGRect(x: 0, y: 0, width: bounds.width, height: lineHeight)
      line.position = CGPoint(x: 0, y: isFlipped ? bounds.height - lineHeight : 0)
    }
  }

  func makeNSView(context: Context) -> ProgressView {
    let view = ProgressView()
    view.wantsLayer = true
    view.layer?.masksToBounds = true
    for gradient in [view.fill, view.line] {
      gradient.anchorPoint = .zero
      gradient.startPoint = CGPoint(x: 0, y: 0.5)
      gradient.endPoint = CGPoint(x: 1, y: 0.5)
      view.layer?.addSublayer(gradient)
    }
    return view
  }

  func updateNSView(_ view: ProgressView, context: Context) {
    let layers = [view.fill, view.line]
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    let fill = layers[0]
    let line = layers[1]
    fill.isHidden = fillAlpha <= 0
    line.isHidden = lineHeight == 0
    view.lineHeight = lineHeight
    view.resizeLayers()
    line.cornerRadius = lineHeight / 2
    line.shadowColor = lineEnd.cgColor
    line.shadowOpacity = shadowAlpha
    line.shadowOffset = .zero
    line.shadowRadius = shadowRadius
    fill.colors = [
      fillTint.withAlphaComponent(fillAlpha).cgColor,
      NSColor.white.withAlphaComponent(fillAlpha * 0.5).cgColor,
    ]
    line.colors = [
      lineStart.cgColor,
      lineEnd.cgColor,
    ]
    for layer in layers {
      layer.removeAnimation(forKey: "progress")
      let animate = remaining > 0 && !layer.isHidden
      let scale = animate ? 1 : fraction
      layer.transform = CATransform3DMakeScale(scale, 1, 1)
      if animate {
        let animation = CABasicAnimation(keyPath: "transform.scale.x")
        animation.fromValue = fraction
        animation.toValue = 1
        animation.duration = remaining
        animation.timingFunction = CAMediaTimingFunction(name: .linear)
        layer.add(animation, forKey: "progress")
      }
    }
  }
}
