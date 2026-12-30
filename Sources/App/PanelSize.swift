import AppKit

enum Strip {
  static let height: CGFloat = 34
  static let radius: CGFloat = 12
  static let controlsWidth: CGFloat = 122
}

enum StripTextVisibility: String, CaseIterable {
  case always
  case hover
  case off

  var title: String {
    switch self {
    case .always: "Всегда"
    case .hover: "При наведении"
    case .off: "Выкл"
    }
  }

  func visible(active: Bool) -> Bool {
    switch self {
    case .always: true
    case .hover: active
    case .off: false
    }
  }
}

struct StripMetrics {
  let lead: CGFloat
  let cover: CGFloat
  let spacing: CGFloat
  let trailText: CGFloat
  let trailControl: CGFloat

  static func current(isNotch: Bool, compactBar: Bool) -> StripMetrics {
    if isNotch {
      return StripMetrics(lead: 7, cover: 20, spacing: 7, trailText: 11, trailControl: 9)
    }
    if compactBar {
      return StripMetrics(lead: 4, cover: 18, spacing: 6, trailText: 10, trailControl: 8)
    }
    return StripMetrics(lead: 5, cover: 24, spacing: 7, trailText: 11, trailControl: 8)
  }

  func trail(hasText: Bool, hasTrailing: Bool) -> CGFloat {
    if hasTrailing { return trailControl }
    return hasText ? trailText : lead
  }
}

enum PanelSize {
  static let minimum: CGFloat = 256
  static let maxStripWidth: CGFloat = 376
  static let drawerWidth: CGFloat = 376
  static let maxDrawerHeight: CGFloat = 396

  static func measure(
    item: Entry?,
    duration: Int,
    expanded: Bool,
    query: String,
    rows: [Entry],
    hasMessage: Bool = false,
    shuffling: Bool = false,
    isFavorited: Bool = false,
    searching: Bool = false,
    showSpotifyFooter: Bool = false,
    active: Bool = true,
    showTitle: Bool = true,
    showArtist: Bool = true,
    showTime: Bool = true,
    showShuffle: Bool = true,
    showLike: Bool = true,
    isNotch: Bool = false,
    compactBar: Bool = false,
    eqExtra: CGFloat = 0
  ) -> CGSize {
    func text(_ s: String, _ size: CGFloat, _ weight: NSFont.Weight = .regular) -> CGFloat {
      (s as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight)])
        .width
    }

    let title = showTitle ? (item?.title ?? "Spotify") : ""
    let artist = showArtist ? (item?.detail ?? "Не запущен") : ""
    let hasText = !title.isEmpty || !artist.isEmpty
    let time =
      showTime
      ? (clock(duration) + " / " + clock(duration) as NSString).size(withAttributes: [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular)
      ]).width : 0
    let statusActive = (showShuffle && shuffling) || (showLike && isFavorited)
    let hasTrailing = showTime || statusActive || eqExtra > 0
    let m = StripMetrics.current(isNotch: isNotch, compactBar: compactBar)
    let trail = m.trail(hasText: hasText, hasTrailing: hasTrailing)
    let idleBase =
      m.lead + m.cover + trail + (hasText ? m.spacing + 4 : 0)
      + (hasTrailing ? m.spacing : 0)
    let statusExtra: CGFloat =
      (statusActive ? (showTime ? 15 : 11) : 0)
      + (eqExtra > 0 ? eqExtra + (showTime || statusActive ? 4 : 0) : 0)
    let titleSize: CGFloat = compactBar ? 11 : 11.5
    let artistSize: CGFloat = title.isEmpty ? titleSize : (compactBar ? 10.5 : 11.5)
    let artistWeight: NSFont.Weight = title.isEmpty ? .semibold : .regular
    let textWidth =
      (title.isEmpty ? 0 : text(title, titleSize, .semibold))
      + (artist.isEmpty ? 0 : text(artist, artistSize, artistWeight))
      + (!title.isEmpty && !artist.isEmpty ? text("  ", artistSize) : 0)
    let plain = idleBase + time + statusExtra + textWidth
    let activeTitleSize: CGFloat = compactBar ? 10 : 11
    let activeArtistSize: CGFloat = compactBar ? 8.5 : 9.5
    let activeText = max(
      title.isEmpty ? 0 : text(title, activeTitleSize, .semibold),
      artist.isEmpty ? 0 : text(artist, activeArtistSize, title.isEmpty ? .semibold : .regular))
    let activeWidth =
      m.lead + m.cover + m.spacing + Strip.controlsWidth + m.trailControl
      + (hasText ? m.spacing + 8 : 0) + activeText
    let targetWidth = active ? max(plain, activeWidth) : plain
    let minWidth = m.lead + m.cover + trail
    let width = ceil(min(maxStripWidth, max(minWidth, targetWidth)))

    if !expanded {
      return CGSize(width: width, height: Strip.height)
    }

    let searchBarHeight: CGFloat = 38
    let gap: CGFloat = 6
    let resultsPadding: CGFloat = 12
    let home = query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    var sections = [CGFloat]()
    if hasMessage { sections.append(22) }
    if home {
      if rows.isEmpty {
        sections.append(36)
      } else {
        sections.append(20)
        sections.append(CGFloat(min(rows.count, 6)) * 48)
      }
    } else if rows.isEmpty {
      if searching {
        sections.append(44)
      } else if showSpotifyFooter {
        sections.append(48)
      }
    } else {
      sections.append(CGFloat(min(rows.count, 6)) * 48)
      if showSpotifyFooter { sections.append(30) }
    }
    let innerHeight = sections.reduce(0, +) + CGFloat(max(0, sections.count - 1)) * 4
    let total =
      sections.isEmpty ? searchBarHeight : searchBarHeight + gap + resultsPadding + innerHeight
    return CGSize(width: drawerWidth, height: ceil(total) + 4)
  }
}

enum PanelGrid {
  // Keep the original nine preferences at their existing anchors.
  static let ids = [
    0, 9, 1, 10, 2, 11, 12, 13, 14, 15, 3, 16, 4, 17, 5, 18, 19, 20, 21, 22, 6, 23, 7, 24, 8,
  ]
  static func cell(_ id: Int) -> (x: Int, y: Int)? {
    guard let index = ids.firstIndex(of: id) else { return nil }
    return (index % 5, index / 5)
  }
}

struct PanelPlacement {
  let envelope, strip, drawer: NSRect
  let above: Bool
  let stripHeight: CGFloat
  let topInset: CGFloat
  var offset: CGFloat { strip.midX - envelope.midX }

  // AppKit measures Y from the bottom. Keep the panel stationary while only its contents widen.
  init(screen: NSRect, anchor: NSPoint?, preset: Int, width: CGFloat, margin: CGFloat = 6) {
    let inset = min(
      max(0, margin), 48, max(0, (screen.width - PanelSize.maxStripWidth) / 2),
      max(0, (screen.height - Strip.height) / 2))
    let f = screen.insetBy(dx: inset, dy: inset)
    let point: NSPoint
    if let cell = PanelGrid.cell(preset) {
      point = NSPoint(
        x: f.minX + CGFloat(cell.x) * f.width / 4,
        y: f.maxY - CGFloat(cell.y) * (f.height - Strip.height) / 4)
    } else {
      point = anchor ?? NSPoint(x: f.midX, y: f.maxY)
    }
    let w = min(width, f.width)
    let hostWidth = min(PanelSize.maxStripWidth, f.width)
    let top = min(max(point.y, f.minY + Strip.height), f.maxY)
    let left = min(max(point.x - w / 2, f.minX), f.maxX - w)
    let outer = min(max(point.x - hostWidth / 2, f.minX), f.maxX - hostWidth)
    stripHeight = Strip.height
    topInset = 0
    strip = NSMakeRect(left, top - Strip.height, w, Strip.height)
    envelope = NSMakeRect(outer, top - Strip.height, hostWidth, Strip.height)
    let below = max(0, strip.minY - f.minY - 6)
    let upper = max(0, f.maxY - strip.maxY - 6)
    above = below < PanelSize.maxDrawerHeight && upper > below
    let h = min(PanelSize.maxDrawerHeight, above ? upper : below)
    drawer = NSMakeRect(outer, above ? top + 6 : strip.minY - 6 - h, hostWidth, h)
  }

  // Exact cutout rect on notched MacBooks (M1 Pro/Max, M2+), nil on regular displays.
  static func notchRect(
    fullScreen: NSRect, visibleFrame: NSRect, leftAux: NSRect?, rightAux: NSRect?
  ) -> NSRect? {
    guard let left = leftAux, let right = rightAux, right.minX > left.maxX else { return nil }
    let barHeight = fullScreen.maxY - visibleFrame.maxY
    guard barHeight >= 22 else { return nil }
    return NSMakeRect(
      round(left.maxX), round(visibleFrame.maxY), round(right.minX - left.maxX), round(barHeight))
  }

  // Fill behind the hardware notch with black and place interactive content directly below it.
  static func hardwareNotch(
    fullScreen: NSRect, visibleFrame: NSRect, notch: NSRect, width: CGFloat
  ) -> PanelPlacement {
    let totalHeight = notch.height + Strip.height
    let w = max(min(width, fullScreen.width), notch.width)
    let hostWidth = min(PanelSize.maxStripWidth, fullScreen.width)
    let bottom = round(fullScreen.maxY - totalHeight)
    let strip = NSMakeRect(round(notch.midX - w / 2), bottom, w, totalHeight)
    let envelope = NSMakeRect(round(notch.midX - hostWidth / 2), bottom, hostWidth, totalHeight)
    let below = max(0, strip.minY - visibleFrame.minY - 6)
    let drawerHeight = min(PanelSize.maxDrawerHeight, below)
    let drawer = NSMakeRect(envelope.minX, strip.minY - 6 - drawerHeight, hostWidth, drawerHeight)
    return PanelPlacement(
      envelope: envelope, strip: strip, drawer: drawer, above: false, stripHeight: Strip.height,
      topInset: notch.height)
  }

  // Place centered inside the macOS menu bar on non-notched displays.
  static func menuBar(
    fullScreen: NSRect, visibleFrame: NSRect, width: CGFloat, notch: Bool = false
  ) -> PanelPlacement {
    let barHeight = fullScreen.maxY - visibleFrame.maxY
    let h =
      notch ? min(Strip.height, max(24, barHeight)) : min(Strip.height, max(22, barHeight - 6))
    let w = min(width, fullScreen.width)
    let hostWidth = min(PanelSize.maxStripWidth, fullScreen.width)
    let bottom = notch ? (fullScreen.maxY - h) : (visibleFrame.maxY + (barHeight - h) / 2)
    let strip = NSMakeRect(round(fullScreen.midX - w / 2), round(bottom), w, h)
    let envelope = NSMakeRect(round(fullScreen.midX - hostWidth / 2), round(bottom), hostWidth, h)
    let below = max(0, visibleFrame.maxY - visibleFrame.minY - 6)
    let drawerHeight = min(PanelSize.maxDrawerHeight, below)
    let drawer = NSMakeRect(
      envelope.minX, visibleFrame.maxY - 6 - drawerHeight, hostWidth, drawerHeight)
    return PanelPlacement(
      envelope: envelope, strip: strip, drawer: drawer, above: false, stripHeight: h, topInset: 0)
  }

  private init(
    envelope: NSRect, strip: NSRect, drawer: NSRect, above: Bool, stripHeight: CGFloat,
    topInset: CGFloat
  ) {
    self.envelope = envelope
    self.strip = strip
    self.drawer = drawer
    self.above = above
    self.stripHeight = stripHeight
    self.topInset = topInset
  }
}

extension PanelPlacement {
  static func menuTopLeft(
    _ size: NSSize, strip: NSRect, screen: NSRect, clickX: CGFloat, avoid: NSRect? = nil
  ) -> NSPoint {
    let bounds = screen.insetBy(dx: 10, dy: 10)
    let below = strip.minY - 9
    let above = strip.maxY + 9
    let spaceBelow = below - bounds.minY
    let spaceAbove = bounds.maxY - above
    let preferAbove = avoid.map { $0.maxY <= strip.minY } ?? (spaceBelow < size.height + 8)
    let up =
      (preferAbove && spaceAbove >= size.height)
      || (spaceBelow < size.height && spaceAbove > spaceBelow)
    let left = min(max(clickX - 14, bounds.minX), bounds.maxX - size.width)
    let top = min(bounds.maxY, max(bounds.minY + size.height, up ? above + size.height : below))
    return NSPoint(x: round(left), y: round(top))
  }
}
