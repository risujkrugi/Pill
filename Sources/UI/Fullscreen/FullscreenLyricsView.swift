import SwiftUI

private struct SyncedLyricsRow: View {
  let line: LyricLine
  let distance: Int?
  let isActive: Bool
  let isPast: Bool
  let ambientColor: Color
  var fontSize: CGFloat = 26
  let onSeek: () -> Void

  @State private var hovered = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    let dist = distance ?? 3
    let baseOpacity: Double = {
      if isActive { return 1.0 }
      if isPast { return 0.24 }
      if dist <= 1 { return 0.50 }
      if dist == 2 { return 0.34 }
      return 0.20
    }()
    let baseBlur: CGFloat = {
      if reduceMotion || isActive || hovered { return 0 }
      if isPast { return 2.2 }
      if dist <= 1 { return 1.0 }
      if dist == 2 { return 2.0 }
      return 3.0
    }()
    let mistOffsetY: CGFloat = {
      if reduceMotion || hovered { return 0 }
      if isActive { return -1.5 }
      if isPast { return -3.0 }
      if dist <= 1 { return 2.0 }
      if dist == 2 { return 3.0 }
      return 4.0
    }()
    // Fixed font size & padding prevent line re-wrapping; scale purely on the GPU.
    let targetScale: CGFloat = {
      if reduceMotion { return 1.0 }
      if isActive { return 1.06 }
      if hovered { return 0.97 }
      return isPast ? 0.88 : 0.92
    }()

    Button(action: onSeek) {
      Text(line.text)
        .font(.system(size: fontSize, weight: .bold))
        .foregroundStyle(.white.opacity(hovered && !isActive ? 0.90 : baseOpacity))
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .shadow(
          color: isActive ? ambientColor.opacity(0.60) : .clear,
          radius: isActive ? 20 : 0
        )
        .blur(radius: baseBlur)
        .scaleEffect(targetScale, anchor: .leading)
        .offset(y: mistOffsetY)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { hovered = $0 }
    .animation(reduceMotion ? nil : PillMotion.expoOut(0.46), value: isActive)
    .animation(reduceMotion ? nil : PillMotion.expoOut(0.46), value: isPast)
    .animation(reduceMotion ? nil : PillMotion.expoOut(0.46), value: dist)
    .animation(reduceMotion ? nil : PillMotion.tactile, value: hovered)
  }
}

struct FullscreenLyricsView: View {
  @ObservedObject var p: Player
  var compact: Bool = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var lyricsKindTag: String {
    switch p.lyrics {
    case .idle: return "idle"
    case .loading: return "loading"
    case .synced: return "synced"
    case .plain: return "plain"
    case .unavailable: return "unavailable"
    }
  }

  private var mistTransition: AnyTransition {
    guard !reduceMotion else { return .opacity }
    return .asymmetric(
      insertion: .modifier(
        active: BlurOffsetModifier(x: 0, y: 12, blur: 8, opacity: 0),
        identity: BlurOffsetModifier(x: 0, y: 0, blur: 0, opacity: 1)
      ),
      removal: .modifier(
        active: BlurOffsetModifier(x: 0, y: -12, blur: 8, opacity: 0),
        identity: BlurOffsetModifier(x: 0, y: 0, blur: 0, opacity: 1)
      )
    )
  }

  private var verticalFadeMask: some View {
    LinearGradient(
      stops: [
        .init(color: .clear, location: 0.0),
        .init(color: .black, location: 0.14),
        .init(color: .black, location: 0.82),
        .init(color: .clear, location: 1.0),
      ],
      startPoint: .top,
      endPoint: .bottom
    )
  }

  var body: some View {
    ZStack {
      switch p.lyrics {
      case .loading:
        VStack(spacing: 10) {
          ProgressView().controlSize(.small)
          Text("Ищу текст песни…")
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.white.opacity(0.55))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .transition(mistTransition)

      case .plain(let lines):
        ScrollView {
          VStack(alignment: .leading, spacing: 14) {
            Spacer().frame(height: 110)
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
              Text(line)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.white.opacity(0.84))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Spacer().frame(height: 140)
          }
          .padding(.horizontal, 8)
        }
        .scrollIndicators(.hidden)
        .mask(verticalFadeMask)
        .transition(mistTransition)

      case .synced(let lines):
        // Keep one ScrollView alive across play/pause/seek so pausing never resets scroll to top.
        TimelineView(.animation(minimumInterval: 0.25, paused: !p.playing || p.preview != nil)) {
          _ in
          let ms = p.preview ?? max(0, min(p.duration, p.timeline.value()))
          syncedList(lines: lines, ms: ms)
        }
        .transition(mistTransition)

      case .idle, .unavailable:
        EmptyView()
      }
    }
    .id("\(p.current?.id ?? "")|\(lyricsKindTag)")
    .animation(
      reduceMotion ? .easeOut(duration: 0.16) : PillMotion.expoOut(0.48),
      value: "\(p.current?.id ?? "")|\(lyricsKindTag)")
  }

  private func syncedList(lines: [LyricLine], ms: Int) -> some View {
    let activeIdx = LyricsService.activeIndex(in: lines, atMs: ms)
    let fontSize: CGFloat = compact ? 19 : 26
    let topPad: CGFloat = compact ? 90 : 160
    let botPad: CGFloat = compact ? 120 : 220

    return ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: compact ? 2 : 4) {
          Spacer().frame(height: topPad)
          ForEach(lines) { line in
            let isActive = activeIdx == line.id
            let isPast = activeIdx.map { line.id < $0 } ?? false
            let dist = activeIdx.map { abs(line.id - $0) }
            SyncedLyricsRow(
              line: line,
              distance: dist,
              isActive: isActive,
              isPast: isPast,
              ambientColor: p.ambientColor,
              fontSize: fontSize
            ) {
              p.seek(toMs: line.timeMs)
            }
            .id(line.id)
          }
          Spacer().frame(height: botPad)
        }
        .padding(.leading, 8)
        .padding(.trailing, compact ? 16 : 36)
      }
      .scrollIndicators(.hidden)
      .mask(verticalFadeMask)
      .onAppear {
        if let activeIdx {
          proxy.scrollTo(activeIdx, anchor: UnitPoint(x: 0.5, y: 0.38))
        }
      }
      .onChange(of: activeIdx) { _, idx in
        guard let idx else { return }
        if reduceMotion {
          proxy.scrollTo(idx, anchor: UnitPoint(x: 0.5, y: 0.38))
        } else {
          withAnimation(PillMotion.expoOut(0.54)) {
            proxy.scrollTo(idx, anchor: UnitPoint(x: 0.5, y: 0.38))
          }
        }
      }
    }
  }
}
