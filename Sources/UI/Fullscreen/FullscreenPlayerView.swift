import SwiftUI

private struct FullscreenScrubber: View {
  @ObservedObject var p: Player
  let width: CGFloat
  var monochrome: Bool = false
  @State private var hovered = false
  @State private var isScrubbing = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    Group {
      if let preview = p.preview {
        scrubberContent(ms: preview)
      } else if p.playing {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
          scrubberContent(ms: max(0, min(p.duration, p.timeline.value())))
        }
      } else {
        scrubberContent(ms: max(0, min(p.duration, p.position)))
      }
    }
  }

  private func scrubberContent(ms: Int) -> some View {
    let fraction: CGFloat = p.duration > 0 ? CGFloat(ms) / CGFloat(p.duration) : 0
    let barHeight: CGFloat = (hovered || isScrubbing) ? 7 : 5
    let remaining = max(0, p.duration - ms)

    return VStack(spacing: 6) {
      GeometryReader { geo in
        let w = max(0, min(geo.size.width, geo.size.width * fraction))
        ZStack(alignment: .leading) {
          Capsule().fill(.white.opacity(0.18)).frame(height: barHeight)
          Capsule()
            .fill(
              LinearGradient(
                colors: monochrome
                  ? [.white.opacity(0.86), .white]
                  : [PillTheme.accent, .white.opacity(0.95)],
                startPoint: .leading,
                endPoint: .trailing
              )
            )
            .frame(width: max(w, p.duration > 0 ? 3 : 0), height: barHeight)

          if (hovered || isScrubbing) && p.duration > 0 {
            Circle()
              .fill(.white)
              .frame(width: 13, height: 13)
              .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
              .offset(x: max(0, min(geo.size.width - 13, w - 6.5)))
              .transition(.scale.combined(with: .opacity))
          }
        }
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .gesture(
          DragGesture(minimumDistance: 0)
            .onChanged { value in
              guard p.duration > 0 else { return }
              isScrubbing = true
              let frac = max(0, min(1, value.location.x / max(geo.size.width, 1)))
              p.preview = Int(frac * Double(p.duration))
            }
            .onEnded { value in
              guard p.duration > 0 else { return }
              let frac = max(0, min(1, value.location.x / max(geo.size.width, 1)))
              isScrubbing = false
              p.seek(toFraction: Double(frac))
              p.preview = nil
            }
        )
      }
      .frame(width: width, height: 18)
      .onHover { hovered = $0 }
      .animation(reduceMotion ? nil : PillMotion.tactile, value: hovered || isScrubbing)

      HStack {
        Text(clock(ms))
        Spacer()
        Text("-" + clock(remaining))
      }
      .font(.system(size: 11, weight: .medium))
      .monospacedDigit()
      .foregroundStyle(.white.opacity(0.58))
      .frame(width: width)
    }
  }
}

struct FullscreenPlayerView: View {
  @ObservedObject var p: Player
  let host: Host
  var streamMode: Bool = false

  @State private var topHovered = false
  @State private var likeBounce = false
  @State private var kickDirection = 0
  @State private var kickTask: Task<Void, Never>?
  @State private var likeTask: Task<Void, Never>?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var trackMetaTransition: AnyTransition {
    guard !reduceMotion else { return .opacity }
    let step = CGFloat(p.lastStep == 0 ? 1 : p.lastStep)
    return .asymmetric(
      insertion: .modifier(
        active: BlurOffsetModifier(x: step * 14, y: 0, blur: 5, opacity: 0),
        identity: BlurOffsetModifier(x: 0, y: 0, blur: 0, opacity: 1)
      ),
      removal: .modifier(
        active: BlurOffsetModifier(x: -step * 14, y: 0, blur: 5, opacity: 0),
        identity: BlurOffsetModifier(x: 0, y: 0, blur: 0, opacity: 1)
      )
    )
  }

  private func kick(_ dir: Int) {
    guard !reduceMotion else { return }
    kickTask?.cancel()
    withAnimation(.spring(response: 0.12, dampingFraction: 0.55)) { kickDirection = dir }
    kickTask = Task { @MainActor in
      try? await Task.sleep(for: .milliseconds(160))
      guard !Task.isCancelled else { return }
      withAnimation(.spring(response: 0.24, dampingFraction: 0.7)) {
        if kickDirection == dir { kickDirection = 0 }
      }
    }
  }

  private func triggerLikeBounce() {
    guard !reduceMotion else { return }
    likeTask?.cancel()
    withAnimation(.spring(response: 0.14, dampingFraction: 0.5)) { likeBounce = true }
    likeTask = Task { @MainActor in
      try? await Task.sleep(for: .milliseconds(180))
      guard !Task.isCancelled else { return }
      withAnimation(.spring(response: 0.28, dampingFraction: 0.62)) { likeBounce = false }
    }
  }

  private func utilityPill(
    _ symbol: String, hint: String, active: Bool = false, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 13, weight: active ? .semibold : .medium))
        .foregroundStyle(active ? PillTheme.accent : .white.opacity(0.92))
        .frame(width: 34, height: 34)
        .background(.ultraThinMaterial, in: Circle())
        .overlay {
          Circle().strokeBorder(
            active ? PillTheme.accent.opacity(0.55) : .white.opacity(0.18), lineWidth: 0.6)
        }
        .contentShape(Circle())
    }
    .buttonStyle(TilePress())
    .help(hint)
    .accessibilityLabel(hint)
  }

  private func playerColumn(artSize: CGFloat, barWidth: CGFloat) -> some View {
    let title = p.current == nil ? "Spotify" : p.credit.title
    let meta = [p.credit.names, p.current?.album ?? ""].filter { !$0.isEmpty }.joined(
      separator: " · ")
    let fav = p.isCurrentLiked

    return VStack(alignment: .center, spacing: 20) {
      ZStack {
        if p.current != nil {
          RoundedRectangle(cornerRadius: 32, style: .continuous)
            .fill(p.ambientColor.opacity(p.playing ? 0.38 : 0.14))
            .frame(width: artSize * 0.92, height: artSize * 0.92)
            .blur(radius: 60)
        }

        Cover(
          item: p.current,
          artworkImage: p.artworkImage,
          size: artSize,
          cornerRadius: 24,
          placeholderSymbol: "music.note"
        )
        .overlay {
          RoundedRectangle(cornerRadius: 24, style: .continuous)
            .strokeBorder(.white.opacity(0.18), lineWidth: 0.8)
        }
        .shadow(color: .black.opacity(0.45), radius: 36, y: 18)
        .scaleEffect(reduceMotion ? 1.0 : (p.playing ? 1.0 : 0.93))
        .animation(reduceMotion ? nil : PillMotion.morph, value: p.playing)
        .id(p.current?.id)
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
        .animation(reduceMotion ? nil : PillMotion.morph, value: p.current?.id)
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onTapGesture {
          p.control("toggle")
        }
      }
      .frame(width: artSize, height: artSize)

      VStack(alignment: .center, spacing: 5) {
        HStack(spacing: 10) {
          SingleLineClip(fade: 18, centered: true) {
            Text(title)
              .font(.system(size: streamMode ? 22 : 25, weight: .bold))
              .foregroundStyle(.white)
          }
          if !streamMode {
            Button {
              triggerLikeBounce()
              p.toggleLikeInSpotify()
            } label: {
              Image(systemName: fav ? "heart.fill" : "heart")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(fav ? PillTheme.accent : .white.opacity(0.66))
                .scaleEffect(likeBounce ? 1.3 : 1.0)
                .frame(width: 28, height: 28)
                .contentShape(Circle())
            }
            .buttonStyle(TilePress())
            .help(fav ? "Убрать из любимых Spotify" : "В любимые Spotify")
          }
        }

        if !meta.isEmpty {
          Text(meta)
            .multilineTextAlignment(.center)
            .font(.system(size: streamMode ? 13.5 : 14.5, weight: .medium))
            .foregroundStyle(.white.opacity(0.68))
            .lineLimit(2)
        }

        if !streamMode {
          Text(p.transientNotice.isEmpty ? " " : p.transientNotice)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(PillTheme.accent.opacity(0.95))
            .frame(height: 16)
            .opacity(p.transientNotice.isEmpty ? 0 : 1)
        }
      }
      .id(p.current?.id)
      .transition(trackMetaTransition)
      .animation(
        reduceMotion ? .easeOut(duration: 0.14) : PillMotion.expoOut(0.42), value: p.current?.id
      )
      .frame(width: barWidth, alignment: .center)

      FullscreenScrubber(p: p, width: barWidth, monochrome: streamMode)

      if !streamMode {
        // Transport controls
        HStack(spacing: 22) {
          Button {
            p.toggleShuffle()
          } label: {
            Image(systemName: "shuffle")
              .font(.system(size: 16, weight: p.shuffling ? .semibold : .medium))
              .foregroundStyle(p.shuffling ? PillTheme.accent : .white.opacity(0.66))
              .frame(width: 34, height: 34)
              .contentShape(Circle())
          }
          .buttonStyle(TilePress())
          .help("Перемешать (S)")

          Button {
            kick(-1)
            p.control("previous")
          } label: {
            Image(systemName: "backward.fill")
              .font(.system(size: 23, weight: .medium))
              .foregroundStyle(.white.opacity(0.92))
              .offset(x: kickDirection < 0 ? -4 : 0)
              .frame(width: 42, height: 42)
              .contentShape(Circle())
          }
          .buttonStyle(TilePress())
          .help("Назад (←)")

          Button {
            p.control("toggle")
          } label: {
            Image(systemName: p.playing ? "pause.fill" : "play.fill")
              .font(.system(size: 25, weight: .semibold))
              .foregroundStyle(.white)
              .contentTransition(.symbolEffect(.replace.downUp))
              .frame(width: 60, height: 60)
              .background(.ultraThinMaterial, in: Circle())
              .overlay {
                Circle().strokeBorder(.white.opacity(0.24), lineWidth: 0.7)
              }
          }
          .buttonStyle(TilePress())
          .help("Пауза / Воспроизведение (Space)")

          Button {
            kick(1)
            p.control("next")
          } label: {
            Image(systemName: "forward.fill")
              .font(.system(size: 23, weight: .medium))
              .foregroundStyle(.white.opacity(0.92))
              .offset(x: kickDirection > 0 ? 4 : 0)
              .frame(width: 42, height: 42)
              .contentShape(Circle())
          }
          .buttonStyle(TilePress())
          .help("Далее (→)")

          Button {
            p.toggleRepeat()
          } label: {
            Image(systemName: "repeat")
              .font(.system(size: 16, weight: p.repeating ? .semibold : .medium))
              .foregroundStyle(p.repeating ? PillTheme.accent : .white.opacity(0.66))
              .frame(width: 34, height: 34)
              .contentShape(Circle())
          }
          .buttonStyle(TilePress())
          .help("Повтор (R)")
        }
        .frame(width: barWidth)

        // Compact volume slider
        HStack(spacing: 10) {
          Image(systemName: p.volume == 0 ? "speaker.slash.fill" : "speaker.fill")
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(0.5))
          GeometryReader { vg in
            let frac = CGFloat(max(0, min(100, p.volume))) / 100.0
            ZStack(alignment: .leading) {
              Capsule().fill(.white.opacity(0.18)).frame(height: 4)
              Capsule().fill(.white.opacity(0.75)).frame(width: vg.size.width * frac, height: 4)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
              DragGesture(minimumDistance: 0)
                .onChanged { value in
                  let f = max(0, min(1, value.location.x / max(vg.size.width, 1)))
                  p.setVolume(to: Int((f * 100).rounded()))
                }
            )
          }
          .frame(width: 150, height: 14)
          Image(systemName: "speaker.wave.3.fill")
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(0.5))
        }
        .frame(width: barWidth)
      }
    }
  }

  var body: some View {
    GeometryReader { geo in
      let compact = geo.size.height < 560
      let hasLyricsPanel =
        p.showLyrics && p.lyrics != .unavailable && p.lyrics != .idle && geo.size.width >= 760
      let centerArtSize = min(
        max(geo.size.height * (streamMode ? 0.52 : 0.44), compact ? 220 : 240),
        compact ? 250 : 420
      )
      let artSize: CGFloat = hasLyricsPanel ? (compact ? 236 : 320) : centerArtSize
      let barWidth: CGFloat =
        hasLyricsPanel ? (compact ? 250 : 320) : min(centerArtSize + 64, compact ? 320 : 460)
      let lyricsWidth = min(geo.size.width * 0.46, 540)

      let isOpen = streamMode || p.fullscreenOpen

      ZStack {
        AmbientBackdrop(
          image: p.artworkImage,
          palette: p.ambientPalette,
          playing: p.playing,
          lightweight: streamMode
        )
        .contentShape(Rectangle())
        .onTapGesture {
          if !streamMode { host.dismissFullscreen() }
        }

        // Top-right controls (respecting notch area)
        if !streamMode {
          VStack {
            HStack(spacing: 10) {
              Spacer()
              utilityPill(
                p.showLyrics ? "quote.bubble.fill" : "quote.bubble",
                hint: "Текст песни (T)",
                active: p.showLyrics && p.lyrics != .unavailable
              ) {
                withAnimation(reduceMotion ? .easeOut(duration: 0.14) : PillMotion.expoOut(0.54)) {
                  p.showLyrics.toggle()
                }
              }
              utilityPill("arrow.up.forward.app", hint: "Открыть трек в Spotify") {
                p.openCurrentInSpotify()
              }
              utilityPill("xmark", hint: "Закрыть (Esc)") {
                host.dismissFullscreen()
              }
            }
            .padding(.top, max(28, geo.safeAreaInsets.top + 16))
            .padding(.trailing, 28)
            .opacity(topHovered ? 1.0 : 0.48)
            .onHover { topHovered = $0 }
            .animation(reduceMotion ? nil : PillMotion.tactile, value: topHovered)
            Spacer()
          }
        }

        // Persistent single HStack: player smoothly slides center <-> left while lyrics dissolve in/out of mist.
        HStack(alignment: .center, spacing: hasLyricsPanel ? (compact ? 28 : 56) : 0) {
          playerColumn(artSize: artSize, barWidth: barWidth)

          FullscreenLyricsView(p: p, compact: compact)
            .frame(width: lyricsWidth, height: geo.size.height * (compact ? 0.88 : 0.80))
            .opacity(hasLyricsPanel ? 1 : 0)
            .blur(radius: (hasLyricsPanel || reduceMotion) ? 0 : 10)
            .offset(x: (hasLyricsPanel || reduceMotion) ? 0 : 28)
            .frame(
              width: hasLyricsPanel ? lyricsWidth : 0,
              height: geo.size.height * (compact ? 0.88 : 0.80)
            )
            .clipped()
            .allowsHitTesting(hasLyricsPanel && !streamMode)
        }
        .padding(.horizontal, hasLyricsPanel ? (compact ? 28 : 56) : 0)
        .scaleEffect(isOpen || reduceMotion ? 1.0 : 0.88)
        .opacity(isOpen ? 1.0 : 0.0)
        .animation(
          reduceMotion ? .easeOut(duration: 0.16) : PillMotion.expoOut(0.56),
          value: hasLyricsPanel
        )
        .animation(
          reduceMotion
            ? .easeOut(duration: 0.14)
            : (isOpen ? PillMotion.expoOut(0.54) : PillMotion.expoOut(0.32)),
          value: isOpen
        )
      }
      .frame(width: geo.size.width, height: geo.size.height)
    }
    .ignoresSafeArea()
    .focusEffectDisabled()
    .clipShape(
      RoundedRectangle(
        cornerRadius: (streamMode || p.fullscreenOpen || reduceMotion) ? 0 : 48,
        style: .continuous
      )
    )
    .scaleEffect(
      (streamMode || p.fullscreenOpen || reduceMotion) ? 1.0 : 0.14,
      anchor: p.fullscreenAnchor
    )
    .blur(radius: (streamMode || p.fullscreenOpen || reduceMotion) ? 0 : 12)
    .opacity((streamMode || p.fullscreenOpen) ? 1.0 : 0.0)
    .animation(
      reduceMotion
        ? .easeOut(duration: 0.14)
        : ((streamMode || p.fullscreenOpen) ? PillMotion.expoOut(0.54) : PillMotion.expoOut(0.34)),
      value: p.fullscreenOpen
    )
  }
}
