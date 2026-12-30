import SwiftUI

private enum StripControl: Hashable {
  case prev, toggle, next, favorite, search
}

private struct StripPressStyle: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed && !reduceMotion ? 0.80 : 1.0)
      .background {
        Circle()
          .fill(.white.opacity(configuration.isPressed ? 0.28 : 0))
          .frame(width: 22, height: 22)
      }
      .animation(
        reduceMotion
          ? nil
          : .spring(response: configuration.isPressed ? 0.09 : 0.24, dampingFraction: 0.65),
        value: configuration.isPressed
      )
  }
}

struct PillStripView: View {
  @ObservedObject var p: Player
  let host: Host

  @Namespace private var stripNS
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var hoveredControl: StripControl?
  @State private var stripHovered = false
  @State private var isScrubbing = false
  @State private var likeBounce = false
  @State private var kickDirection = 0
  @State private var sheenProgress: CGFloat = -0.45
  @State private var sheenActive = false
  @State private var beadActive = false
  @State private var beadProgress: CGFloat = 0
  @State private var beadResetTask: Task<Void, Never>?
  @State private var displayedHUD: PillHUDFlash?
  @State private var hudVisible = false
  @State private var hudClearTask: Task<Void, Never>?
  @State private var kickTask: Task<Void, Never>?
  @State private var likeTask: Task<Void, Never>?
  @State private var sheenTask: Task<Void, Never>?

  @AppStorage("panelInMenuBar") private var inMenuBar = true
  @AppStorage("stripMenuStyle") private var stripMenuStyle = "notch"
  @AppStorage("stripSolidBlack") private var stripSolidBlack = true
  @AppStorage("stripTitleMode") private var titleModeRaw = StripTextVisibility.always.rawValue
  @AppStorage("stripArtistMode") private var artistModeRaw = StripTextVisibility.always.rawValue
  @AppStorage("stripShowTime") private var showTime = true
  @AppStorage("stripShowShuffle") private var showShuffle = true
  @AppStorage("stripShowLike") private var showLike = true
  @AppStorage("stripPlayingEffect") private var playingEffectRaw = PlayingEffect.off.rawValue
  @AppStorage("stripEffectColor") private var effectColorRaw = PlayingEffectColor.system.rawValue
  @State private var spinAccum: Double = 0
  @State private var spinStart: Date?

  private var playingEffect: PlayingEffect {
    PlayingEffect(rawValue: playingEffectRaw) ?? .off
  }
  private var effectTint: Color {
    switch PlayingEffectColor(rawValue: effectColorRaw) ?? .system {
    case .system: PillTheme.accent
    case .cover: p.ambientColor
    case .white: .white
    }
  }
  private var dimmed: Bool {
    p.pauseDimmed && isPaused && !p.active && !p.expanded && !stripHovered && !isScrubbing
      && !hudVisible
  }
  private var dimMotion: Animation? {
    reduceMotion ? nil : (dimmed ? .easeInOut(duration: 0.85) : .easeOut(duration: 0.16))
  }
  private var isPaused: Bool { !p.playing && p.current != nil }
  private var isNotch: Bool { p.notchTopInset > 0 || (inMenuBar && stripMenuStyle == "notch") }
  private var solidBlack: Bool { stripSolidBlack || p.notchTopInset > 0 }
  private var compactBar: Bool { !isNotch && p.stripHeight <= 28 }
  private var metrics: StripMetrics {
    StripMetrics.current(isNotch: isNotch, compactBar: compactBar)
  }
  private var topRadius: CGFloat { isNotch ? 0 : (compactBar ? p.stripHeight / 2 : Strip.radius) }
  private var bottomRadius: CGFloat {
    isNotch ? 11 : (compactBar ? p.stripHeight / 2 : Strip.radius)
  }
  private var stripShape: UnevenRoundedRectangle {
    UnevenRoundedRectangle(
      topLeadingRadius: topRadius, bottomLeadingRadius: bottomRadius,
      bottomTrailingRadius: bottomRadius, topTrailingRadius: topRadius, style: .continuous)
  }
  private var coverSize: CGFloat { metrics.cover }
  private var coverRadius: CGFloat {
    playingEffect.isCircularCover
      ? coverSize / 2
      : (isNotch ? 5 : (compactBar ? coverSize * 0.34 : 7))
  }
  private var showTitle: Bool {
    (StripTextVisibility(rawValue: titleModeRaw) ?? .always).visible(active: p.active)
  }
  private var showArtist: Bool {
    (StripTextVisibility(rawValue: artistModeRaw) ?? .always).visible(active: p.active)
  }
  private var showTextInStrip: Bool {
    showTitle || showArtist || (p.active && p.preview != nil) || !p.transientNotice.isEmpty
      || p.spotify.automationDenied
  }

  private var trackTransition: AnyTransition {
    guard !reduceMotion else { return .opacity }
    let step = CGFloat(p.lastStep == 0 ? 1 : p.lastStep)
    return .asymmetric(
      insertion: .modifier(
        active: BlurOffsetModifier(x: step * 10, y: 0, blur: 2.2, opacity: 0),
        identity: BlurOffsetModifier(x: 0, y: 0, blur: 0, opacity: 1)
      ),
      removal: .modifier(
        active: BlurOffsetModifier(x: -step * 10, y: 0, blur: 2.2, opacity: 0),
        identity: BlurOffsetModifier(x: 0, y: 0, blur: 0, opacity: 1)
      )
    )
  }

  private var coverView: some View {
    ZStack {
      if p.current != nil {
        Circle()
          .fill(p.ambientColor.opacity(p.playing ? 0.34 : 0.14))
          .frame(width: coverSize, height: coverSize)
          .blur(radius: compactBar ? 5 : 7)
          .scaleEffect(p.active ? 1.15 : 1.0)
      }

      TimelineView(
        .animation(
          minimumInterval: 1.0 / 30.0,
          paused: !(playingEffect.isCircularCover && p.playing && p.stripVisible && !reduceMotion))
      ) { ctx in
        let angle =
          playingEffect.isCircularCover && !reduceMotion
          ? spinAccum + (spinStart.map { ctx.date.timeIntervalSince($0) * 90.0 } ?? 0)
          : 0
        Cover(
          item: p.current, artworkImage: p.artworkImage, size: coverSize, cornerRadius: coverRadius
        )
        .overlay {
          if playingEffect.isCircularCover {
            Circle()
              .fill(.black)
              .frame(width: 4.5, height: 4.5)
              .overlay {
                Circle().strokeBorder(.white.opacity(0.45), lineWidth: 0.6)
              }
          }
        }
        .rotationEffect(.degrees(angle))
      }
      .saturation(isPaused ? 0.45 : 1.0)
      .brightness(isPaused ? -0.08 : 0)
      .overlay {
        if isPaused {
          RoundedRectangle(cornerRadius: coverRadius, style: .continuous)
            .fill(.black.opacity(0.46))
            .overlay {
              HStack(spacing: compactBar ? 2 : 2.5) {
                Capsule()
                  .fill(.white)
                  .frame(width: compactBar ? 2 : 2.5, height: max(6, coverSize * 0.38))
                Capsule()
                  .fill(.white)
                  .frame(width: compactBar ? 2 : 2.5, height: max(6, coverSize * 0.38))
              }
              .scaleEffect(y: isPaused ? 1.0 : 0.25)
            }
            .transition(.opacity)
        }
      }
      .overlay {
        RoundedRectangle(cornerRadius: coverRadius, style: .continuous)
          .strokeBorder(
            isPaused ? .clear : .white.opacity(p.active ? 0.28 : 0.10),
            lineWidth: 0.5
          )
      }
      .modifier(
        CoverKickModifier(
          effect: playingEffect,
          meter: host.meter,
          playing: p.playing,
          baseScale: reduceMotion ? 1.0 : (p.active ? 1.05 : (p.playing ? 1.0 : 0.95))
        )
      )
      .animation(PillMotion.tactile, value: p.active)
      .animation(reduceMotion ? nil : PillMotion.expoOut(0.28), value: isPaused)
      .id(p.current?.id)
      .transition(.opacity)
      .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: p.current?.id)
    }
    .frame(width: coverSize, height: coverSize)
    .contentShape(Rectangle())
    .onTapGesture {
      host.openFullscreen()
    }
    .help("На весь экран")
  }

  private func unifiedLine(
    title: String,
    artist: String,
    notice: String,
    isWarning: Bool,
    titleSize: CGFloat,
    artistSize: CGFloat
  ) -> AttributedString {
    var out = AttributedString()
    if !title.isEmpty {
      var part = AttributedString(title)
      part.font = .system(size: titleSize, weight: .semibold)
      part.foregroundColor = .white
      out.append(part)
    }
    let trailing = !notice.isEmpty ? notice : artist
    if !trailing.isEmpty {
      if !out.characters.isEmpty {
        var sep = AttributedString("  ")
        sep.font = .system(size: artistSize, weight: .regular)
        out.append(sep)
      }
      var part = AttributedString(trailing)
      let primaryArtist = title.isEmpty && notice.isEmpty
      part.font = .system(
        size: primaryArtist ? titleSize : artistSize,
        weight: !notice.isEmpty ? .medium : (primaryArtist ? .semibold : .regular)
      )
      part.foregroundColor =
        !notice.isEmpty
        ? (isWarning ? .orange.opacity(0.95) : PillTheme.accent.opacity(0.95))
        : (p.spotify.automationDenied
          ? .orange.opacity(0.95) : .white.opacity(primaryArtist ? 1.0 : 0.68))
      out.append(part)
    }
    return out
  }

  private var infoView: some View {
    let rawTitle = p.current == nil ? "Spotify" : p.credit.title
    let rawArtist =
      p.spotify.automationDenied
      ? "Разреши управление Spotify →"
      : (p.current != nil ? p.credit.names : (p.spotifyRunning ? "Пауза" : "Не запущен"))
    let title = showTitle ? rawTitle : ""
    let artist = (showArtist || p.spotify.automationDenied) ? rawArtist : ""
    let hasToast = !p.transientNotice.isEmpty
    let isWarning =
      p.spotify.automationDenied
      || p.transientNotice.lowercased().contains("ошиб")
      || p.transientNotice.lowercased().contains("нет ")

    return Group {
      if p.active {
        let primaryArtist = title.isEmpty && !artist.isEmpty
        VStack(alignment: .leading, spacing: compactBar ? -1.5 : -0.5) {
          if !title.isEmpty {
            SingleLineClip(fade: 14) {
              Text(title)
                .font(.system(size: compactBar ? 10 : 11, weight: .semibold))
                .foregroundStyle(.white)
            }
            .matchedGeometryEffect(id: "title", in: stripNS, properties: .position)
          }
          if let target = p.preview {
            SingleLineClip(fade: 14) {
              Text(clock(target))
                .font(.system(size: compactBar ? 8.5 : 9.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(PillTheme.accent.opacity(0.95))
            }
            .matchedGeometryEffect(id: "artist", in: stripNS, properties: .position)
          } else if hasToast {
            SingleLineClip(fade: 14) {
              Text(p.transientNotice)
                .font(.system(size: compactBar ? 8.5 : 9.5, weight: .medium))
                .foregroundStyle(
                  isWarning ? Color.orange.opacity(0.95) : PillTheme.accent.opacity(0.95)
                )
            }
            .matchedGeometryEffect(id: "artist", in: stripNS, properties: .position)
          } else if !artist.isEmpty {
            SingleLineClip(fade: 14) {
              Text(artist)
                .font(
                  .system(
                    size: primaryArtist ? (compactBar ? 10 : 11) : (compactBar ? 8.5 : 9.5),
                    weight: primaryArtist ? .semibold : .regular)
                )
                .foregroundStyle(
                  p.spotify.automationDenied
                    ? Color.orange.opacity(0.95) : .white.opacity(primaryArtist ? 1.0 : 0.76)
                )
            }
            .matchedGeometryEffect(id: "artist", in: stripNS, properties: .position)
          }
        }
      } else {
        SingleLineClip(fade: 14) {
          Text(
            unifiedLine(
              title: title,
              artist: artist,
              notice: hasToast ? p.transientNotice : "",
              isWarning: isWarning,
              titleSize: compactBar ? 11 : 11.5,
              artistSize: compactBar ? 10.5 : 11.5
            )
          )
        }
        .modifier(
          TextShimmerModifier(
            enabled: playingEffect == .textShimmer,
            meter: host.meter,
            playing: p.playing,
            tint: effectTint
          )
        )
        .matchedGeometryEffect(id: "title", in: stripNS, properties: .position)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .contentShape(Rectangle())
    .onTapGesture {
      if p.spotify.automationDenied {
        p.openAutomationSettings()
      } else if p.transientNotice.contains("Универсальный доступ") {
        p.openAccessibilitySettings()
      }
    }
    .help(
      p.transientNotice.isEmpty
        ? (rawArtist.isEmpty ? rawTitle : "\(rawTitle) · \(rawArtist)") : p.transientNotice
    )
    .animation(reduceMotion ? nil : .easeInOut(duration: 0.30), value: p.transientNotice)
  }

  private var hasIdleReadout: Bool {
    (showLike && p.isCurrentLiked) || (showShuffle && p.shuffling) || showTime
      || playingEffect.eqWidth > 0
  }

  private var idleReadout: some View {
    HStack(spacing: 4) {
      if playingEffect.eqWidth > 0 {
        PlayingEQFX(effect: playingEffect, meter: host.meter, playing: p.playing, tint: effectTint)
      }
      if showLike && p.isCurrentLiked {
        Image(systemName: "heart.fill")
          .font(.system(size: 8.5))
          .foregroundStyle(PillTheme.accent)
          .shadow(color: PillTheme.accent.opacity(0.55), radius: 3)
          .help("В любимых Spotify")
      } else if showShuffle && p.shuffling {
        Image(systemName: "shuffle")
          .font(.system(size: 8.5, weight: .semibold))
          .foregroundStyle(PillTheme.accent.opacity(0.9))
          .help("Перемешивание включено")
      }

      if showTime {
        StripClockLabel(p: p)
      }
    }
    .blur(radius: p.active && !reduceMotion ? 2.5 : 0)
    .scaleEffect(p.active && !reduceMotion ? 0.88 : 1.0, anchor: .trailing)
    .opacity(p.active || !hasIdleReadout ? 0 : 1)
    .animation(reduceMotion ? .easeOut(duration: 0.1) : PillMotion.morph, value: p.active)
    .allowsHitTesting(false)
  }

  private func kick(_ direction: Int) {
    guard !reduceMotion else { return }
    kickTask?.cancel()
    withAnimation(.spring(response: 0.12, dampingFraction: 0.55)) {
      kickDirection = direction
    }
    kickTask = Task { @MainActor in
      try? await Task.sleep(for: .milliseconds(160))
      guard !Task.isCancelled else { return }
      withAnimation(.spring(response: 0.24, dampingFraction: 0.7)) {
        if kickDirection == direction { kickDirection = 0 }
      }
    }
  }

  private func triggerLikeBounce() {
    guard !reduceMotion else { return }
    likeTask?.cancel()
    withAnimation(.spring(response: 0.14, dampingFraction: 0.5)) {
      likeBounce = true
    }
    likeTask = Task { @MainActor in
      try? await Task.sleep(for: .milliseconds(180))
      guard !Task.isCancelled else { return }
      withAnimation(.spring(response: 0.28, dampingFraction: 0.62)) {
        likeBounce = false
      }
    }
  }

  private func transportButton(
    _ control: StripControl,
    symbol: String,
    hint: String,
    index: Int,
    tint: Color = .white,
    run: @escaping () -> Void
  ) -> some View {
    let isHover = hoveredControl == control
    let revealDelay = p.active && !reduceMotion ? Double(index) * 0.028 : 0
    let kickOffset: CGFloat =
      (control == .prev && kickDirection < 0)
      ? -3.0 : ((control == .next && kickDirection > 0) ? 3.0 : 0)
    let iconScale: CGFloat = (control == .favorite && likeBounce) ? 1.28 : 1.0

    return Button(action: run) {
      ZStack {
        if isHover {
          Capsule()
            .fill(.white.opacity(0.16))
            .frame(width: min(22, p.stripHeight - 4), height: min(22, p.stripHeight - 4))
            .matchedGeometryEffect(id: "btnHover", in: stripNS)
        }

        Image(systemName: symbol)
          .font(
            .system(
              size: control == .favorite ? (compactBar ? 9.5 : 10.5) : (compactBar ? 10 : 11),
              weight: .medium
            )
          )
          .foregroundStyle(tint)
          .shadow(
            color: (control == .favorite && p.isCurrentLiked)
              ? PillTheme.accent.opacity(0.65) : .clear,
            radius: 5
          )
          .contentTransition(.symbolEffect(.replace.downUp))
          .scaleEffect(iconScale)
          .offset(x: kickOffset)
          .animation(reduceMotion ? nil : PillMotion.tactile, value: symbol)
          .animation(reduceMotion ? nil : PillMotion.tactile, value: tint)
      }
      .frame(width: 24, height: min(28, p.stripHeight - 2))
      .contentShape(Rectangle())
    }
    .buttonStyle(StripPressStyle())
    .help(hint)
    .accessibilityLabel(hint)
    .onHover { inside in
      withAnimation(reduceMotion ? nil : PillMotion.tactile) {
        if inside {
          hoveredControl = control
        } else if hoveredControl == control {
          hoveredControl = nil
        }
      }
    }
    .opacity(p.active ? 1 : 0)
    .blur(radius: (p.active || reduceMotion) ? 0 : 2.0)
    .scaleEffect(p.active || reduceMotion ? 1 : 0.78)
    .offset(x: p.active || reduceMotion ? 0 : 4)
    .animation(
      reduceMotion
        ? .easeOut(duration: 0.1)
        : (p.active ? PillMotion.morph.delay(revealDelay) : .easeOut(duration: 0.16)),
      value: p.active
    )
  }

  private var transport: some View {
    let fav = p.isCurrentLiked
    return HStack(spacing: 0) {
      transportButton(.prev, symbol: "backward.fill", hint: "Назад", index: 0) {
        kick(-1)
        p.control("previous")
      }
      transportButton(
        .toggle,
        symbol: p.playing ? "pause.fill" : "play.fill",
        hint: "Пауза или воспроизведение",
        index: 1
      ) {
        p.control("toggle")
      }
      transportButton(.next, symbol: "forward.fill", hint: "Далее", index: 2) {
        kick(1)
        p.control("next")
      }
      transportButton(
        .favorite,
        symbol: fav ? "heart.fill" : "heart",
        hint: fav ? "Убрать из любимых Spotify" : "В любимые Spotify",
        index: 3,
        tint: fav ? PillTheme.accent : .white.opacity(0.92)
      ) {
        triggerLikeBounce()
        p.toggleLikeInSpotify()
      }
      transportButton(
        .search,
        symbol: p.expanded ? "chevron.up" : "magnifyingglass",
        hint: p.expanded ? "Скрыть поиск" : "Поиск и история",
        index: 4,
        tint: p.expanded ? PillTheme.accent : .white.opacity(0.92)
      ) {
        host.show(!p.expanded)
      }
    }
    .frame(width: Strip.controlsWidth, alignment: .trailing)
    .allowsHitTesting(p.active)
  }

  @ViewBuilder
  private func hudContent(_ flash: PillHUDFlash) -> some View {
    HStack(spacing: 5) {
      switch flash.kind {
      case .seekBack, .seekFwd:
        Text(flash.text)
          .font(.system(size: 11.5, weight: .bold))
          .monospacedDigit()
          .tracking(0.4)
      case .prev:
        Image(systemName: "backward.end.fill")
          .font(.system(size: 9.5, weight: .semibold))
        Text(flash.text)
          .font(.system(size: 10.5, weight: .bold))
          .tracking(0.8)
      case .next:
        Text(flash.text)
          .font(.system(size: 10.5, weight: .bold))
          .tracking(0.8)
        Image(systemName: "forward.end.fill")
          .font(.system(size: 9.5, weight: .semibold))
      case .like:
        Image(systemName: "heart.fill")
          .font(.system(size: 10, weight: .semibold))
        Text(flash.text)
          .font(.system(size: 10.5, weight: .bold))
          .tracking(0.8)
      case .unliked:
        Image(systemName: "heart.slash")
          .font(.system(size: 10, weight: .semibold))
        Text(flash.text)
          .font(.system(size: 10.5, weight: .bold))
          .tracking(0.8)
      }
    }
  }

  var body: some View {
    let showTrailing = hasIdleReadout || p.active
    let m = metrics
    return HStack(spacing: m.spacing) {
      coverView
        .animation(dimMotion) { $0.opacity(dimmed ? 0.50 : 1) }

      if showTextInStrip {
        ZStack(alignment: .leading) {
          infoView
            .animation(dimMotion) { $0.opacity(dimmed ? 0.60 : 1) }
            .id(p.current?.id)
            .transition(trackTransition)
        }
        .clipped()
        .animation(reduceMotion ? .easeOut(duration: 0.12) : PillMotion.morph, value: p.current?.id)
        .animation(reduceMotion ? nil : PillMotion.morph, value: p.active)
      }

      if showTrailing {
        ZStack(alignment: .trailing) {
          if hasIdleReadout {
            idleReadout
              .animation(dimMotion) { $0.opacity(dimmed ? 0.48 : 1) }
          }
          if p.active {
            Color.clear.frame(width: Strip.controlsWidth, height: 1)
          }
        }
        .layoutPriority(3)
        .animation(reduceMotion ? nil : PillMotion.morph, value: p.active)
      }
    }
    .padding(.leading, m.lead)
    .padding(.trailing, m.trail(hasText: showTextInStrip, hasTrailing: showTrailing))
    .overlay(alignment: .trailing) {
      transport
        .padding(.trailing, m.trailControl)
    }
    .frame(height: p.stripHeight)
    .padding(.top, p.notchTopInset)
    .frame(width: p.stripWidth, height: p.stripHeight + p.notchTopInset, alignment: .bottom)
    .shadow(color: .black.opacity(solidBlack ? 0 : 0.20), radius: 0.5, y: 0.5)
    .background {
      StripProgressLayer(
        p: p, stripHovered: stripHovered, isScrubbing: $isScrubbing,
        topRadius: topRadius, bottomRadius: bottomRadius
      )
      .animation(dimMotion) { $0.opacity(dimmed ? 0.24 : 1) }
    }
    .pane(
      stripShape,
      solidBlack: solidBlack,
      tint: p.expanded ? .clear : p.ambientColor.opacity(p.playing ? 0.08 : 0.03)
    )
    .overlay {
      if sheenActive && !reduceMotion {
        GeometryReader { geo in
          LinearGradient(
            colors: [
              .clear,
              .white.opacity(0.08),
              .white.opacity(0.62),
              PillTheme.accent.opacity(0.32),
              .clear,
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
          )
          .frame(width: max(84, geo.size.width * 0.34), height: geo.size.height * 2.2)
          .rotationEffect(.degrees(18))
          .offset(x: geo.size.width * sheenProgress - 40, y: -geo.size.height * 0.55)
        }
        .clipShape(stripShape)
        .allowsHitTesting(false)
      }
    }
    .overlay(alignment: .bottom) {
      if isPaused {
        LinearGradient(
          colors: [
            .clear,
            PillTheme.accent.opacity(0.82),
            .white.opacity(0.92),
            PillTheme.accent.opacity(0.82),
            .clear,
          ],
          startPoint: .leading,
          endPoint: .trailing
        )
        .frame(height: 1.5)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity)
        .animation(dimMotion) { $0.opacity(dimmed ? 0.12 : 0.82) }
        .transition(.opacity)
        .allowsHitTesting(false)
      } else if playingEffect != .off {
        let progress =
          p.duration > 0
          ? min(
            1, max(0, CGFloat(p.playing ? p.timeline.value() : p.position) / CGFloat(p.duration)))
          : 0
        PlayingBackgroundFX(
          effect: playingEffect,
          meter: host.meter,
          playing: p.playing,
          tint: effectTint,
          duration: p.duration,
          progress: progress
        )
        .clipShape(stripShape)
        .allowsHitTesting(false)
      }
    }
    .overlay {
      if beadActive && !reduceMotion {
        GeometryReader { geo in
          Capsule()
            .fill(
              LinearGradient(
                colors: [PillTheme.accent, .white],
                startPoint: .leading,
                endPoint: .trailing
              )
            )
            .frame(width: 14, height: 3)
            .shadow(color: PillTheme.accent.opacity(0.85), radius: 5)
            .position(x: geo.size.width * beadProgress, y: geo.size.height - 2)
        }
        .clipShape(stripShape)
        .allowsHitTesting(false)
      }
    }
    .overlay {
      if let flash = displayedHUD {
        let isLike = flash.kind == .like || flash.kind == .unliked
        let tintColor = PillTheme.accent
        ZStack {
          stripShape
            .fill(.ultraThinMaterial.opacity(solidBlack ? 0.45 : 0.76))
          stripShape
            .fill(
              LinearGradient(
                colors: [
                  tintColor.opacity(isLike ? 0.30 : 0.24),
                  Color.black.opacity(solidBlack ? 0.62 : 0.28),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
              )
            )
          hudContent(flash)
            .padding(.top, p.notchTopInset)
            .foregroundStyle(
              isLike
                ? Color.white
                : Color(red: 0.94, green: 0.98, blue: 1.0)
            )
            .shadow(color: tintColor.opacity(0.50), radius: 6)
        }
        .opacity(hudVisible ? 1 : 0)
        .scaleEffect((hudVisible || reduceMotion) ? 1.0 : 0.93)
        .blur(radius: (hudVisible || reduceMotion) ? 0 : 3.5)
        .allowsHitTesting(false)
      }
    }
    // Apply one animated boundary to the pause edge, HUD and all playback effects.
    .clipShape(stripShape)
    .modifier(
      BassPunchModifier(
        enabled: playingEffect == .bassPunch,
        meter: host.meter,
        playing: p.playing,
        isNotch: isNotch
      )
    )
    .scaleEffect(
      x: p.stripVisible || reduceMotion ? 1 : (p.notchTopInset > 0 ? 0.94 : 0.96),
      y: p.stripVisible || reduceMotion ? 1 : (p.notchTopInset > 0 ? 0.88 : 0.96),
      anchor: isNotch ? .top : .center
    )
    .blur(radius: (p.stripVisible || reduceMotion) ? 0 : 5)
    .opacity(p.stripVisible ? 1 : 0)
    .animation(
      reduceMotion
        ? .easeOut(duration: 0.18)
        : PillMotion.expoOut(0.42),
      value: p.stripVisible
    )
    .animation(reduceMotion ? nil : PillMotion.expoOut(0.28), value: isPaused)
    .onAppear {
      if p.playing && playingEffect.isCircularCover && spinStart == nil {
        spinStart = Date()
      }
    }
    .onChange(of: p.playing) { _, playing in
      if playing && playingEffect.isCircularCover {
        if spinStart == nil { spinStart = Date() }
      } else if let s = spinStart {
        spinAccum += Date().timeIntervalSince(s) * 90.0
        spinStart = nil
      }
    }
    .onChange(of: playingEffectRaw) { _, _ in
      if p.playing && playingEffect.isCircularCover {
        if spinStart == nil { spinStart = Date() }
      } else if let s = spinStart {
        spinAccum += Date().timeIntervalSince(s) * 90.0
        spinStart = nil
      }
    }
    .onHover { stripHovered = $0 }
    .onChange(of: p.hudFlash?.id) { _, _ in
      hudClearTask?.cancel()
      guard let flash = p.hudFlash else {
        withAnimation(reduceMotion ? .easeOut(duration: 0.18) : PillMotion.expoOut(0.42)) {
          hudVisible = false
        }
        hudClearTask = Task { @MainActor in
          try? await Task.sleep(for: .milliseconds(440))
          guard !Task.isCancelled, !hudVisible else { return }
          displayedHUD = nil
        }
        return
      }

      displayedHUD = flash
      withAnimation(reduceMotion ? .easeOut(duration: 0.14) : PillMotion.expoOut(0.24)) {
        hudVisible = true
      }

      guard !reduceMotion else { return }
      switch flash.kind {
      case .seekFwd, .seekBack:
        beadResetTask?.cancel()
        let startPos: CGFloat = flash.kind == .seekFwd ? 0.06 : 0.94
        let endPos: CGFloat = flash.kind == .seekFwd ? 0.94 : 0.06
        var noAnim = Transaction()
        noAnim.disablesAnimations = true
        withTransaction(noAnim) {
          beadProgress = startPos
          beadActive = true
        }
        DispatchQueue.main.async {
          withAnimation(PillMotion.expoOut(0.44)) {
            beadProgress = endPos
          }
        }
        beadResetTask = Task { @MainActor in
          try? await Task.sleep(for: .milliseconds(480))
          guard !Task.isCancelled else { return }
          beadActive = false
        }
      case .next, .prev, .like, .unliked:
        break
      }
    }
    .onChange(of: p.stripSheenTick) { _, _ in
      guard !reduceMotion else { return }
      sheenTask?.cancel()
      sheenProgress = -0.45
      sheenActive = true
      withAnimation(PillMotion.expoOut(0.62)) {
        sheenProgress = 1.35
      }
      sheenTask = Task { @MainActor in
        try? await Task.sleep(for: .milliseconds(660))
        guard !Task.isCancelled else { return }
        sheenActive = false
      }
    }
    .onChange(of: p.active) { _, active in
      if !active {
        hoveredControl = nil
        isScrubbing = false
      }
    }
  }
}
