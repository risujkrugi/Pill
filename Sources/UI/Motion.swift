import SwiftUI

enum PillTheme {
  static let accent = Color(nsColor: .controlAccentColor)
}

enum PillMotion {
  static func expoOut(_ d: Double) -> Animation {
    .timingCurve(0.16, 1.0, 0.30, 1.0, duration: d)
  }

  static func power4Out(_ d: Double) -> Animation {
    .timingCurve(0.18, 1.0, 0.28, 1.0, duration: d)
  }

  static let morph: Animation = .spring(response: 0.38, dampingFraction: 0.86, blendDuration: 0.08)
  static let tactile: Animation = .spring(response: 0.22, dampingFraction: 0.68)
  static let drawerOpen: Animation = expoOut(0.64)
  static let drawerClose: Animation = expoOut(0.34)
}

struct RadialRevealShape: Shape {
  var progress: CGFloat
  var origin: UnitPoint

  var animatableData: CGFloat {
    get { progress }
    set { progress = newValue }
  }

  func path(in rect: CGRect) -> Path {
    if progress >= 0.999 { return Path(rect) }
    if progress <= 0.001 { return Path() }

    let cx = rect.minX + rect.width * origin.x
    let cy = rect.minY + rect.height * origin.y
    let maxX = max(abs(cx - rect.minX), abs(rect.maxX - cx))
    let maxY = max(abs(cy - rect.minY), abs(rect.maxY - cy))
    let radius = (hypot(maxX, maxY) + 24) * max(0, min(1, progress))

    return Path(
      ellipseIn: CGRect(x: cx - radius, y: cy - radius, width: radius * 2, height: radius * 2))
  }
}

struct StaggerItemModifier: ViewModifier {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let index: Int
  let shown: Bool

  func body(content: Content) -> some View {
    let delay = 0.06 + Double(min(max(index, 0), 7)) * 0.035
    let anim: Animation? =
      reduceMotion
      ? .easeOut(duration: 0.12)
      : (shown ? PillMotion.power4Out(0.40).delay(delay) : .easeOut(duration: 0.14))

    return
      content
      .offset(y: (shown || reduceMotion) ? 0 : 14)
      .scaleEffect((shown || reduceMotion) ? 1 : 0.985, anchor: .top)
      .opacity(shown ? 1 : 0)
      .animation(anim, value: shown)
  }
}

struct BlurOffsetModifier: ViewModifier {
  let x: CGFloat
  let y: CGFloat
  let blur: CGFloat
  let opacity: Double

  func body(content: Content) -> some View {
    content
      .offset(x: x, y: y)
      .blur(radius: blur)
      .opacity(opacity)
  }
}

extension View {
  func pane(_ radius: CGFloat, tint: Color = .clear) -> some View {
    pane(
      UnevenRoundedRectangle(
        topLeadingRadius: radius, bottomLeadingRadius: radius,
        bottomTrailingRadius: radius, topTrailingRadius: radius, style: .continuous),
      tint: tint
    )
  }

  func pane(_ shape: UnevenRoundedRectangle, solidBlack: Bool = false, tint: Color = .clear)
    -> some View
  {
    let isNotch = shape.cornerRadii.topLeading == 0
    return
      self
      .background {
        ZStack {
          if solidBlack {
            shape.fill(Color.black)
          } else {
            shape.fill(.clear).glassEffect(.regular, in: shape)
            shape.fill(Color(white: 0.08).opacity(0.68))
            if tint != .clear {
              shape.fill(tint)
            }
          }
        }
        .allowsHitTesting(false)
      }
      .overlay {
        shape
          .strokeBorder(
            LinearGradient(
              colors: solidBlack
                ? (isNotch
                  ? [.clear, .white.opacity(0.06), .white.opacity(0.11)]
                  : [.white.opacity(0.14), .white.opacity(0.08)])
                : [.white.opacity(0.22), .white.opacity(0.04)],
              startPoint: .top,
              endPoint: .bottom
            ),
            lineWidth: 0.5
          )
          .padding(.top, isNotch ? -1 : 0)
          .allowsHitTesting(false)
      }
      .clipShape(shape)
  }

  func staggerItem(_ index: Int, shown: Bool) -> some View {
    modifier(StaggerItemModifier(index: index, shown: shown))
  }
}

// Single-line text clip without ellipsis: full text when it fits, soft edge fade on overflow.
struct SingleLineClip<Content: View>: View {
  var fade: CGFloat = 14
  var centered: Bool = false
  @ViewBuilder let content: () -> Content

  var body: some View {
    ViewThatFits(in: .horizontal) {
      content()
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
      content()
        .lineLimit(1)
        .hidden()
        .overlay(alignment: centered ? .center : .leading) {
          content()
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
        }
        .clipped()
        .mask {
          GeometryReader { geo in
            let frac = min(0.32, fade / max(geo.size.width, 1))
            LinearGradient(
              stops: centered
                ? [
                  .init(color: .clear, location: 0),
                  .init(color: .black, location: frac),
                  .init(color: .black, location: 1 - frac),
                  .init(color: .clear, location: 1),
                ]
                : [
                  .init(color: .black, location: 0),
                  .init(color: .black, location: 1 - frac),
                  .init(color: .clear, location: 1),
                ],
              startPoint: .leading,
              endPoint: .trailing
            )
          }
        }
    }
  }
}
