import SwiftUI

enum RootMode {
  case surface
  case drawer
  case fullscreen
  case stream
}

struct Cover: View {
  let item: Entry?
  var artworkImage: NSImage? = nil
  var size: CGFloat = 24
  var cornerRadius: CGFloat = 7
  var placeholderSymbol: String? = nil

  var body: some View {
    Group {
      if let artworkImage {
        Image(nsImage: artworkImage)
          .resizable()
          .scaledToFill()
      } else {
        AsyncImage(url: item?.image) { phase in
          if let image = phase.image {
            image.resizable().scaledToFill()
          } else {
            ZStack {
              Color.white.opacity(0.08)
              if let placeholderSymbol {
                Image(systemName: placeholderSymbol)
                  .font(.system(size: max(9, size * 0.42), weight: .medium))
                  .foregroundStyle(.white.opacity(0.65))
              } else {
                Image(nsImage: PillBrand.mark)
                  .renderingMode(.template).resizable().scaledToFit()
                  .frame(width: size * 0.72)
                  .foregroundStyle(.white.opacity(0.82))
                  .accessibilityLabel(PillBrand.name)
              }
            }
          }
        }
      }
    }
    .frame(width: size, height: size)
    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
  }
}

struct PillRootView: View {
  @ObservedObject var p: Player
  let host: Host
  var mode: RootMode = .surface

  var body: some View {
    Group {
      switch mode {
      case .surface:
        PillStripView(p: p, host: host).offset(x: p.stripOffset)
      case .drawer:
        if p.expanded || p.drawerOpen {
          DrawerView(p: p, host: host)
        } else {
          Color.clear
        }
      case .fullscreen:
        if p.presentation == .fullscreen {
          FullscreenPlayerView(p: p, host: host)
        } else {
          Color.clear
        }
      case .stream:
        if p.streamDisplayActive {
          FullscreenPlayerView(p: p, host: host, streamMode: true)
        } else {
          Color.clear
        }
      }
    }
    .font(.system(size: 12))
    .buttonStyle(.plain)
    .frame(
      maxWidth: .infinity,
      maxHeight: .infinity,
      alignment: (mode == .fullscreen || mode == .stream) ? .center : .top
    )
    .tint(PillTheme.accent)
    .focusEffectDisabled()
    .environment(\.colorScheme, .dark)
  }
}
