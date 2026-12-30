import SwiftUI

struct StreamModalView: View {
  @ObservedObject var p: Player
  @ObservedObject var sound: StreamSound
  let host: Host
  @State private var closeHovered = false
  @State private var actionHovered = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var statusText: String {
    if p.streamDisplayActive {
      return sound.status.isEmpty ? "Экран активен" : sound.status
    }
    return "Виртуальный экран для Discord"
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 13) {
      HStack(spacing: 10) {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
          .fill(Color(red: 0.24, green: 0.68, blue: 0.94).opacity(0.20))
          .frame(width: 28, height: 28)
          .overlay {
            Image(systemName: "tv.fill")
              .font(.system(size: 13, weight: .semibold, design: .rounded))
              .foregroundStyle(Color(red: 0.38, green: 0.78, blue: 0.98))
          }

        VStack(alignment: .leading, spacing: 1.5) {
          Text("Стрим")
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .foregroundStyle(.white.opacity(0.96))
          Text(statusText)
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(0.48))
            .lineLimit(1)
        }

        Spacer(minLength: 8)

        Button {
          host.closeStreamModal()
        } label: {
          Image(systemName: "xmark.circle.fill")
            .font(.system(size: 18, weight: .semibold, design: .rounded))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(.white.opacity(closeHovered ? 0.92 : 0.46))
        }
        .buttonStyle(PressScaleStyle())
        .focusEffectDisabled()
        .onHover { closeHovered = $0 }
        .animation(.easeOut(duration: 0.14), value: closeHovered)
        .help("Закрыть")
      }

      VStack(spacing: 0) {
        HStack {
          Text("Качество")
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(.white.opacity(0.92))
          Spacer()
          StreamQuality(host: host, width: 148)
        }
        .padding(.vertical, 7.5)

        Rectangle().fill(SettingsPalette.divider).frame(height: 1)

        StreamVolume(sound: sound, width: 148)
      }
      .padding(.horizontal, 14)
      .background(
        SettingsPalette.cardBg,
        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
      )

      Button {
        withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.80)) {
          host.setStreamDisplayEnabled(!p.streamDisplayActive)
        }
      } label: {
        HStack(spacing: 6) {
          Image(systemName: p.streamDisplayActive ? "stop.circle.fill" : "play.circle.fill")
            .font(.system(size: 13, weight: .semibold, design: .rounded))
          Text(p.streamDisplayActive ? "Остановить стрим" : "Включить стрим")
            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .frame(height: 30)
        .background(
          p.streamDisplayActive
            ? (actionHovered ? SettingsPalette.controlHover : SettingsPalette.controlBg)
            : PillTheme.accent.opacity(actionHovered ? 0.96 : 0.88),
          in: RoundedRectangle(cornerRadius: 9, style: .continuous)
        )
      }
      .buttonStyle(PressScaleStyle())
      .focusEffectDisabled()
      .onHover { actionHovered = $0 }
      .animation(.easeOut(duration: 0.14), value: actionHovered)
    }
    .padding(18)
    .frame(width: 344)
    .background(
      SettingsPalette.sidebarBg,
      in: RoundedRectangle(cornerRadius: 20, style: .continuous)
    )
    .animation(
      reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.82),
      value: p.streamDisplayActive
    )
    .environment(\.colorScheme, .dark)
    .focusEffectDisabled()
  }
}
