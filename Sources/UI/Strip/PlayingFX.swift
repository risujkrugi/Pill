import SwiftUI

struct PlayingBackgroundFX: View {
  let effect: PlayingEffect
  @ObservedObject var meter: MusicReactive
  let playing: Bool
  let tint: Color
  let duration: Int
  let progress: CGFloat
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    if !reduceMotion && playing {
      GeometryReader { geo in
        let w = geo.size.width
        let h = geo.size.height
        let lv = meter.level
        let bs = meter.bass
        let kk = meter.kick

        ZStack(alignment: .bottom) {
          switch effect {
          case .bottomBreath:
            LinearGradient(
              colors: [
                .clear,
                tint.opacity(0.35 + lv * 0.60),
                .white.opacity(0.28 + bs * 0.68),
                tint.opacity(0.35 + lv * 0.60),
                .clear,
              ],
              startPoint: .leading,
              endPoint: .trailing
            )
            .frame(height: 1.5 + bs * 1.4)
            .padding(.horizontal, max(6, 18 - lv * 10))
            .scaleEffect(x: 0.72 + lv * 0.28, y: 1, anchor: .center)
            .shadow(color: tint.opacity(0.35 + bs * 0.55), radius: 3 + bs * 4)
            .opacity(0.30 + lv * 0.70)

          case .centerPulse:
            LinearGradient(
              colors: [
                .clear,
                tint.opacity(0.95),
                .white.opacity(0.95),
                tint.opacity(0.95),
                .clear,
              ],
              startPoint: .leading,
              endPoint: .trailing
            )
            .frame(height: 2.0)
            .padding(.horizontal, 6)
            .scaleEffect(x: 0.10 + max(kk, bs * 0.7) * 0.92, y: 1, anchor: .center)
            .opacity(min(1, kk * 1.15 + bs * 0.22))
            .shadow(color: tint.opacity(0.8 * kk), radius: 5)

          case .auroraDrift:
            let shiftA = (lv - 0.5) * w * 0.42
            let shiftB = (0.5 - bs) * w * 0.36
            Ellipse()
              .fill(tint.opacity(0.22 + lv * 0.38))
              .frame(width: w * 0.62, height: h * 1.6)
              .blur(radius: 14)
              .offset(x: -w * 0.14 + shiftA, y: h * 0.68)
            Ellipse()
              .fill(Color.white.opacity(0.08 + bs * 0.22))
              .frame(width: w * 0.52, height: h * 1.4)
              .blur(radius: 14)
              .offset(x: w * 0.18 + shiftB, y: h * 0.72)

          case .risingSparks:
            let sparks: [(CGFloat, Int)] = [
              (0.14, 0), (0.28, 1), (0.44, 2), (0.60, 3), (0.74, 4), (0.86, 5),
            ]
            ZStack {
              ForEach(Array(sparks.enumerated()), id: \.offset) { idx, item in
                let band = meter.bands[item.1]
                let energy = min(1, band * 0.85 + kk * 0.45)
                Circle()
                  .fill(.white)
                  .frame(width: 2.5 + energy * 1.5, height: 2.5 + energy * 1.5)
                  .shadow(color: tint.opacity(0.9), radius: 4)
                  .position(
                    x: w * item.0,
                    y: h - 3 - CGFloat(energy) * min(22, h * 0.72)
                  )
                  .opacity(max(0.08, energy * 0.95))
              }
            }

          case .liquidProgress:
            if duration > 0 {
              ZStack(alignment: .leading) {
                Rectangle()
                  .fill(.white.opacity(0.10))
                  .frame(height: 2.5)
                LinearGradient(
                  colors: [
                    tint.opacity(0.75),
                    .white.opacity(0.75 + bs * 0.25),
                    tint.opacity(0.85 + lv * 0.15),
                  ],
                  startPoint: .leading,
                  endPoint: .trailing
                )
                .frame(width: max(2, w * progress), height: 2.0 + bs * 1.2)
                .shadow(color: tint.opacity(0.35 + bs * 0.6), radius: 2 + bs * 5)
              }
            }

          case .splitEdge:
            let spread = 4 + bs * 16
            LinearGradient(
              colors: [.clear, tint.opacity(0.85 + lv * 0.15), .clear],
              startPoint: .leading,
              endPoint: .trailing
            )
            .frame(height: 1.5)
            .padding(.horizontal, 14)
            .offset(x: -spread)
            LinearGradient(
              colors: [.clear, .white.opacity(0.55 + bs * 0.45), .clear],
              startPoint: .leading,
              endPoint: .trailing
            )
            .frame(height: 1.5)
            .padding(.horizontal, 14)
            .offset(x: spread)

          case .ambientPool:
            Ellipse()
              .fill(
                RadialGradient(
                  colors: [
                    tint.opacity(0.38 + max(bs, kk) * 0.56),
                    .clear,
                  ],
                  center: .center,
                  startRadius: 2,
                  endRadius: w * 0.42
                )
              )
              .frame(width: w * (0.58 + bs * 0.34), height: 18 + kk * 10)
              .blur(radius: 6)
              .offset(y: 7)

          case .bassKick:
            LinearGradient(
              colors: [
                .clear,
                tint.opacity(0.45 + bs * 0.55),
                .white.opacity(0.4 + kk * 0.6),
                tint.opacity(0.45 + bs * 0.55),
                .clear,
              ],
              startPoint: .leading,
              endPoint: .trailing
            )
            .frame(height: 2.0 + kk * 1.5)
            .padding(.horizontal, 8)
            .scaleEffect(x: 0.45 + max(bs * 0.45, kk * 0.55), y: 1, anchor: .center)
            .opacity(0.25 + max(bs * 0.45, kk * 0.75))
            .shadow(color: tint.opacity(0.75 * max(bs, kk)), radius: 6)

          default:
            EmptyView()
          }
        }
        .frame(width: w, height: h, alignment: .bottom)
      }
      .transition(.opacity)
      .allowsHitTesting(false)
    }
  }
}

struct PlayingEQFX: View {
  let effect: PlayingEffect
  @ObservedObject var meter: MusicReactive
  let playing: Bool
  let tint: Color
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    if effect == .miniEQ {
      HStack(alignment: .bottom, spacing: 2) {
        ForEach([0, 1, 3, 5], id: \.self) { idx in
          let amp = playing && !reduceMotion ? max(0.20, meter.bands[idx]) : 0.20
          Capsule()
            .fill(
              LinearGradient(
                colors: [.white, tint],
                startPoint: .top,
                endPoint: .bottom
              )
            )
            .frame(width: 2.2, height: 12 * amp)
        }
      }
      .frame(width: 15, height: 12, alignment: .bottom)
      .animation(.easeOut(duration: 0.08), value: meter.bands)
      .allowsHitTesting(false)
    } else if effect == .symmetryEQ {
      HStack(alignment: .center, spacing: 1.8) {
        ForEach(0..<6, id: \.self) { idx in
          let amp = playing && !reduceMotion ? max(0.18, meter.bands[idx]) : 0.18
          Capsule()
            .fill(idx.isMultiple(of: 2) ? Color.white.opacity(0.88) : tint)
            .frame(width: 1.9, height: 13 * amp)
        }
      }
      .frame(width: 21, height: 13, alignment: .center)
      .animation(.easeOut(duration: 0.08), value: meter.bands)
      .allowsHitTesting(false)
    }
  }
}

struct TextShimmerModifier: ViewModifier {
  let enabled: Bool
  @ObservedObject var meter: MusicReactive
  let playing: Bool
  let tint: Color
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func body(content: Content) -> some View {
    if enabled && playing && !reduceMotion {
      let glow = min(1, meter.level * 0.65 + meter.kick * 0.55)
      let pos = 0.2 + meter.bass * 0.65
      content.overlay {
        LinearGradient(
          stops: [
            .init(color: .clear, location: max(0, pos - 0.28)),
            .init(color: tint.opacity(0.45 + glow * 0.55), location: pos),
            .init(color: .white.opacity(0.35 * glow), location: min(1, pos + 0.10)),
            .init(color: .clear, location: min(1, pos + 0.28)),
          ],
          startPoint: .leading,
          endPoint: .trailing
        )
        .blendMode(.sourceAtop)
        .allowsHitTesting(false)
      }
      .compositingGroup()
    } else {
      content
    }
  }
}

struct CoverKickModifier: ViewModifier {
  let effect: PlayingEffect
  @ObservedObject var meter: MusicReactive
  let playing: Bool
  let baseScale: CGFloat
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func body(content: Content) -> some View {
    let activeKick =
      !reduceMotion && playing && (effect == .bassKick || effect == .vinylBass)
      ? max(meter.kick * 0.16, meter.bass * 0.06) : 0
    content.scaleEffect(baseScale + CGFloat(activeKick))
  }
}

struct BassPunchModifier: ViewModifier {
  let enabled: Bool
  @ObservedObject var meter: MusicReactive
  let playing: Bool
  let isNotch: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func body(content: Content) -> some View {
    let punch =
      enabled && playing && !reduceMotion
      ? min(1.0, max(meter.kick, meter.bass * 0.65)) : 0
    // Strictly scale + subtle downward thump on kick: no blinking, no glow, no border.
    content
      .scaleEffect(
        x: 1.0 + CGFloat(punch) * 0.042,
        y: 1.0 + CGFloat(punch) * 0.075,
        anchor: isNotch ? .top : .center
      )
      .offset(y: CGFloat(punch) * 2.2)
  }
}
