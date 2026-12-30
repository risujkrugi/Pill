import SwiftUI

struct DrawerView: View {
  @ObservedObject var p: Player
  let host: Host

  @Namespace private var drawerNS
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var revealProgress: CGFloat = 0
  @State private var panelAlpha: Double = 0
  @State private var itemsShown = false
  @State private var hoveredIndex: Int?
  @State private var footerHovered = false

  private var showResultsPane: Bool {
    p.home || !p.matches.isEmpty || !p.searchIssue.isEmpty
      || p.searchState == .searching || p.searchState == .settled
  }

  private var revealMotion: Animation {
    reduceMotion ? .easeOut(duration: 0.12) : PillMotion.morph
  }

  private func syncReveal(_ open: Bool) {
    if reduceMotion {
      withAnimation(.easeOut(duration: 0.14)) {
        revealProgress = open ? 1 : 0
        panelAlpha = open ? 1 : 0
        itemsShown = open
      }
      return
    }
    if open {
      withAnimation(PillMotion.drawerOpen) {
        revealProgress = 1
      }
      withAnimation(.easeOut(duration: 0.22)) {
        panelAlpha = 1
      }
      itemsShown = true
    } else {
      itemsShown = false
      hoveredIndex = nil
      footerHovered = false
      withAnimation(PillMotion.drawerClose) {
        revealProgress = 0
      }
      withAnimation(.easeIn(duration: 0.24)) {
        panelAlpha = 0
      }
    }
  }

  private func iconButton(
    _ name: String,
    hint: String,
    tint: Color = .white.opacity(0.76),
    active: Bool = false,
    run: @escaping () -> Void
  ) -> some View {
    Button(action: run) {
      Image(systemName: name)
        .font(.system(size: 12, weight: active ? .semibold : .medium))
        .foregroundStyle(tint)
        .frame(width: 24, height: 24)
        .background {
          Circle().fill(active ? PillTheme.accent.opacity(0.20) : .white.opacity(0))
        }
        .contentShape(Circle())
    }
    .buttonStyle(TilePress())
    .help(hint)
    .accessibilityLabel(hint)
  }

  private func badgeText(for item: Entry, isPinned: Bool) -> (text: String, accented: Bool)? {
    if item.id.hasPrefix("pill:") { return nil }
    if !p.home && item.source == .local && item.kind == "track" {
      return ("История", true)
    }
    if isPinned { return nil }
    switch item.kind {
    case "artist": return ("Артист", false)
    case "album": return ("Альбом", false)
    case "playlist": return ("Плейлист", false)
    case "track": return !p.home ? ("Трек", false) : nil
    default: return nil
    }
  }

  private var searchBar: some View {
    HStack(spacing: 6) {
      Image(systemName: "magnifyingglass")
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(.white.opacity(0.55))

      SearchField(player: p)
        .frame(maxWidth: .infinity)
        .frame(height: 18)

      if p.searchingOnline {
        ProgressView()
          .controlSize(.mini)
          .scaleEffect(0.65)
          .frame(width: 18, height: 18)
      }

      if !p.query.isEmpty {
        iconButton("xmark.circle.fill", hint: "Очистить", tint: .white.opacity(0.6)) {
          p.query = ""
        }
      }

      iconButton(
        "shuffle",
        hint: p.shuffling ? "Выключить перемешивание" : "Перемешать очередь Spotify",
        tint: p.shuffling ? PillTheme.accent : .white.opacity(0.68),
        active: p.shuffling
      ) {
        p.toggleShuffle()
      }

      iconButton(
        "repeat",
        hint: p.repeating ? "Выключить повтор" : "Повторять в Spotify",
        tint: p.repeating ? PillTheme.accent : .white.opacity(0.68),
        active: p.repeating
      ) {
        p.toggleRepeat()
      }
    }
    .padding(.leading, 12)
    .padding(.trailing, 7)
    .frame(width: PanelSize.drawerWidth, height: 38)
    .pane(13)
  }

  private func rowView(_ item: Entry, index: Int) -> some View {
    let selected = p.selection == index
    let isHovered = hoveredIndex == index
    let isPinned = p.pinnedItems.contains { $0.id == item.id }
    let isAction = item.id.hasPrefix("pill:")
    let isArtist = item.kind == "artist"
    let badge = badgeText(for: item, isPinned: isPinned)

    return HStack(spacing: 6) {
      Button {
        p.choose(item)
      } label: {
        HStack(spacing: 10) {
          ZStack {
            if isAction {
              let icon =
                item.id.hasPrefix("pill:pin:")
                ? "pin.fill"
                : (item.id.hasPrefix("pill:playlink:") ? "play.fill" : "arrow.up.right")
              RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(PillTheme.accent.opacity(0.20))
                .overlay {
                  Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(PillTheme.accent)
                }
            } else {
              Cover(
                item: item,
                size: 30,
                cornerRadius: isArtist ? 15 : 8,
                placeholderSymbol: isArtist ? "person.fill" : "music.note"
              )
            }
            if isHovered && !isAction {
              RoundedRectangle(cornerRadius: isArtist ? 15 : 8, style: .continuous)
                .fill(.black.opacity(0.45))
                .overlay {
                  Image(systemName: "play.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                }
                .transition(.opacity)
            }
          }
          .frame(width: 30, height: 30)

          VStack(alignment: .leading, spacing: 2) {
            SingleLineClip(fade: 14) {
              Text(item.title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white)
            }
            if !item.detail.isEmpty {
              SingleLineClip(fade: 14) {
                Text(item.detail)
                  .font(.system(size: 10.5))
                  .foregroundStyle(.white.opacity(0.58))
              }
            }
          }

          Spacer(minLength: 4)

          if isPinned && !isHovered {
            Image(systemName: "pin.fill")
              .font(.system(size: 9.5))
              .foregroundStyle(PillTheme.accent.opacity(0.85))
          } else if let badge {
            Text(badge.text)
              .font(.system(size: 9, weight: .medium))
              .foregroundStyle(badge.accented ? PillTheme.accent : .white.opacity(0.58))
              .padding(.horizontal, 6)
              .padding(.vertical, 2)
              .background(
                badge.accented ? PillTheme.accent.opacity(0.16) : .white.opacity(0.08),
                in: Capsule()
              )
          }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, minHeight: 46)
        .contentShape(Rectangle())
      }

      if isPinned && isHovered {
        iconButton("pin.slash", hint: "Открепить", tint: .white.opacity(0.65)) {
          p.unpin(item.id)
        }
        .transition(.scale.combined(with: .opacity))
      }
    }
    .padding(.horizontal, 10)
    .frame(height: 48)
    .background {
      if selected {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
          .fill(.white.opacity(0.11))
          .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
              .strokeBorder(.white.opacity(0.10), lineWidth: 0.5)
          }
          .matchedGeometryEffect(id: "rowSel", in: drawerNS)
      }
    }
    .id(index)
    .contextMenu {
      if !isAction {
        Button("Открыть в Spotify") { p.spotify.openInSpotify(item.id) }
      }
      if item.id.hasPrefix("spotify:") {
        if isPinned {
          Button("Открепить") { p.unpin(item.id) }
        } else {
          Button("Закрепить в Pill") { p.pinEntry(item) }
        }
      }
    }
    .staggerItem(index, shown: itemsShown)
  }

  private var resultsPane: some View {
    let trimmed = p.query.trimmingCharacters(in: .whitespacesAndNewlines)
    let overhead: CGFloat =
      56 + (p.searchIssue.isEmpty ? 0 : 26) + (p.home ? 24 : p.searchState == .settled ? 34 : 0)
    let rowsHeight = min(CGFloat(min(6, p.matches.count)) * 48, max(0, p.drawerHeight - overhead))
    let footerSelected = !p.matches.isEmpty && p.selection == p.matches.count

    return VStack(spacing: 4) {
      if !p.searchIssue.isEmpty {
        HStack(spacing: 6) {
          Image(systemName: "info.circle.fill")
            .font(.system(size: 10.5))
            .foregroundStyle(Color.orange.opacity(0.9))
          Text(p.searchIssue)
            .font(.system(size: 10.5))
            .foregroundStyle(.white.opacity(0.84))
            .lineLimit(1)
          Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background(
          .orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 7, style: .continuous)
        )
        .help(p.searchIssue)
      }

      if p.home && p.matches.isEmpty {
        Text("Введи трек, альбом, артиста или ссылку Spotify")
          .font(.system(size: 11))
          .foregroundStyle(.white.opacity(0.50))
          .lineLimit(1)
          .frame(maxWidth: .infinity)
          .frame(height: 36)
      } else if p.home {
        HStack {
          Text("Недавнее")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.white.opacity(0.52))
          Spacer()
          if !p.listeningSummary.isEmpty {
            Text(p.listeningSummary)
              .font(.system(size: 9.5))
              .foregroundStyle(.white.opacity(0.38))
          }
        }
        .padding(.horizontal, 8)
        .frame(height: 20)
      }

      if !p.home && p.matches.isEmpty && p.searchState == .searching {
        HStack(spacing: 8) {
          ProgressView()
            .controlSize(.small)
            .scaleEffect(0.75)
          Text(p.submittingSearch ? "Ищу и включаю «\(trimmed)»…" : "Ищу «\(trimmed)»…")
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(.white.opacity(0.72))
            .lineLimit(1)
          Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .frame(height: 44)
      }

      if !p.matches.isEmpty {
        ScrollViewReader { proxy in
          ScrollView {
            VStack(spacing: 0) {
              ForEach(Array(p.matches.enumerated()), id: \.element.id) { i, item in
                rowView(item, index: i)
              }
            }
            .contentShape(Rectangle())
            // Compute hovered row directly from local Y so animations and scroll never desync hover.
            .onContinuousHover(coordinateSpace: .local) { phase in
              switch phase {
              case .active(let point):
                let idx = Int(point.y / 48)
                if p.matches.indices.contains(idx) {
                  if hoveredIndex != idx { hoveredIndex = idx }
                  if p.selection != idx {
                    withAnimation(reduceMotion ? nil : PillMotion.tactile) {
                      p.selection = idx
                    }
                  }
                } else {
                  hoveredIndex = nil
                  if p.selection != nil {
                    withAnimation(reduceMotion ? nil : PillMotion.tactile) { p.selection = nil }
                  }
                }
              case .ended:
                hoveredIndex = nil
                if p.selection != nil {
                  withAnimation(reduceMotion ? nil : PillMotion.tactile) { p.selection = nil }
                }
              }
            }
          }
          .scrollIndicators(.hidden)
          .frame(height: rowsHeight)
          .onChange(of: p.keyboardScrollTick) { _, _ in
            if let sel = p.selection, p.matches.indices.contains(sel) {
              proxy.scrollTo(sel)
            }
          }
          .onChange(of: p.matches.first?.id) { _, _ in
            hoveredIndex = nil
            proxy.scrollTo(0, anchor: .top)
          }
        }
        .transition(.opacity)
      }

      if !p.home && p.searchState == .settled && p.matches.isEmpty {
        Button {
          p.openQueryInSpotify()
        } label: {
          HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
              .fill(PillTheme.accent.opacity(0.20))
              .frame(width: 30, height: 30)
              .overlay {
                Image(systemName: "arrow.up.right")
                  .font(.system(size: 11, weight: .semibold))
                  .foregroundStyle(PillTheme.accent)
              }
            VStack(alignment: .leading, spacing: 1) {
              Text("Не найдено · открыть «\(trimmed)» в Spotify")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(1)
              Text("Нажми Enter или кликни, чтобы посмотреть все результаты")
                .font(.system(size: 9.5))
                .foregroundStyle(.white.opacity(0.54))
                .lineLimit(1)
            }
            Spacer(minLength: 0)
          }
          .padding(.horizontal, 10)
          .frame(maxWidth: .infinity)
          .frame(height: 48)
          .background(
            .white.opacity(footerHovered ? 0.12 : 0.08),
            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
          )
          .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
              .strokeBorder(PillTheme.accent.opacity(0.35), lineWidth: 0.6)
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(TilePress())
        .onHover { footerHovered = $0 }
      } else if !p.home && p.searchState == .settled && !p.matches.isEmpty {
        Button {
          p.openQueryInSpotify()
        } label: {
          HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
              .font(.system(size: 10, weight: .medium))
              .foregroundStyle(
                footerSelected || footerHovered ? PillTheme.accent : .white.opacity(0.5))
            Text("Все результаты «\(trimmed)» в Spotify ↗")
              .font(.system(size: 10.5, weight: .medium))
              .foregroundStyle(footerSelected || footerHovered ? .white : .white.opacity(0.62))
              .lineLimit(1)
            Spacer(minLength: 4)
            Text("⌘↩")
              .font(.system(size: 9.5, weight: .medium, design: .monospaced))
              .foregroundStyle(.white.opacity(0.42))
          }
          .padding(.horizontal, 10)
          .frame(maxWidth: .infinity)
          .frame(height: 30)
          .background(
            .white.opacity(footerSelected ? 0.11 : (footerHovered ? 0.07 : 0)),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
          )
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
          footerHovered = inside
          withAnimation(reduceMotion ? nil : PillMotion.tactile) {
            if inside {
              p.selection = p.matches.count
            } else if p.selection == p.matches.count {
              p.selection = nil
            }
          }
        }
      }
    }
    .padding(6)
    .frame(width: PanelSize.drawerWidth)
    .fixedSize(horizontal: false, vertical: true)
    .pane(17)
    .animation(reduceMotion ? nil : PillMotion.tactile, value: p.searchState)
    .animation(reduceMotion ? nil : PillMotion.tactile, value: p.matches.count)
  }

  var body: some View {
    let pinBottom = p.drawerOrigin.y > 0.5
    VStack(spacing: 6) {
      if pinBottom && showResultsPane { resultsPane.transition(.opacity) }
      searchBar.layoutPriority(1)
      if !pinBottom && showResultsPane { resultsPane.transition(.opacity) }
    }
    .frame(width: PanelSize.drawerWidth)
    .frame(maxHeight: .infinity, alignment: pinBottom ? .bottom : .top)
    .scaleEffect((panelAlpha > 0.5 || reduceMotion) ? 1.0 : 0.965, anchor: p.drawerOrigin)
    .offset(y: (panelAlpha > 0.5 || reduceMotion) ? 0 : (pinBottom ? 8 : -8))
    .clipShape(RadialRevealShape(progress: revealProgress, origin: p.drawerOrigin))
    .opacity(reduceMotion ? (p.drawerOpen ? 1 : 0) : panelAlpha)
    .animation(reduceMotion ? .easeOut(duration: 0.12) : PillMotion.drawerOpen, value: panelAlpha)
    .animation(revealMotion, value: showResultsPane)
    .onAppear {
      if p.drawerOpen {
        syncReveal(true)
      } else {
        revealProgress = 0
        panelAlpha = 0
        itemsShown = false
      }
    }
    .onChange(of: p.drawerOpen) { _, open in
      syncReveal(open)
    }
    .onChange(of: p.query) { _, _ in
      hoveredIndex = nil
      footerHovered = false
    }
  }
}

struct TilePress: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) private var reduced

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed && !reduced ? 0.94 : 1)
      .opacity(configuration.isPressed ? 0.80 : 1)
      .animation(.smooth(duration: 0.14), value: configuration.isPressed)
  }
}
