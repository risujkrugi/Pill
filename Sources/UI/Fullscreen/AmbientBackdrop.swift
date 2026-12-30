import SwiftUI

struct AmbientBackdrop: View {
  let image: NSImage?
  let palette: (Color, Color, Color)
  let playing: Bool
  var lightweight: Bool = false

  @State private var drift = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    let darkBase = Color(red: 0.03, green: 0.03, blue: 0.04)
    let deepTint = Color(red: 0.06, green: 0.06, blue: 0.08)
    let animateDrift = drift && playing && !reduceMotion && !lightweight
    let midX: Float = animateDrift ? 0.62 : 0.44
    let midY: Float = animateDrift ? 0.38 : 0.52

    GeometryReader { geo in
      ZStack {
        darkBase

        if !lightweight, let image {
          Image(nsImage: image)
            .resizable()
            .scaledToFill()
            .frame(width: geo.size.width * 1.15, height: geo.size.height * 1.15)
            .blur(radius: 95)
            .saturation(1.4)
            .opacity(0.42)
            .scaleEffect(animateDrift ? 1.07 : 1.0)
        }

        // Living 3×3 MeshGradient tinted by extracted artwork palette.
        MeshGradient(
          width: 3,
          height: 3,
          points: [
            [0.0, 0.0], [0.5, 0.0], [1.0, 0.0],
            [0.0, 0.5], [midX, midY], [1.0, 0.5],
            [0.0, 1.0], [0.5, 1.0], [1.0, 1.0],
          ],
          colors: [
            darkBase, palette.1.opacity(playing ? 0.62 : 0.30), darkBase,
            palette.0.opacity(playing ? 0.46 : 0.20), palette.2.opacity(playing ? 0.68 : 0.32),
            palette.1.opacity(playing ? 0.48 : 0.22),
            deepTint, palette.0.opacity(playing ? 0.52 : 0.24), darkBase,
          ]
        )
        .opacity(lightweight ? 0.92 : 0.82)
        .blendMode(.screen)

        // Readability veil ensures crisp white lyrics even on bright/white album covers.
        Color.black.opacity(0.34)

        RadialGradient(
          colors: [.clear, .black.opacity(0.68)],
          center: .center,
          startRadius: min(geo.size.width, geo.size.height) * 0.28,
          endRadius: max(geo.size.width, geo.size.height) * 0.78
        )
      }
      .frame(width: geo.size.width, height: geo.size.height)
      .clipped()
    }
    .ignoresSafeArea()
    .focusEffectDisabled()
    .onAppear {
      guard !reduceMotion, !lightweight else { return }
      withAnimation(.easeInOut(duration: 12).repeatForever(autoreverses: true)) {
        drift = true
      }
    }
  }
}
