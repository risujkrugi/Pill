import AppKit

extension Host {
  func options() -> NSMenu {
    let m = NSMenu()
    m.autoenablesItems = false
    m.showsStateColumn = false
    m.font = .systemFont(ofSize: 12.5)

    func add(
      _ title: String,
      _ action: Selector,
      image: NSImage? = nil,
      checked: Bool = false,
      key: String = ""
    ) {
      let label = checked ? title + " ✓" : title
      let item = m.addItem(withTitle: label, action: action, keyEquivalent: key)
      item.target = self
      if checked { item.setAccessibilityLabel(title + ", включено") }
      item.image = image
    }

    if p.current != nil {
      let subtitle = p.credit.names.isEmpty ? "" : " · \(p.credit.names)"
      let raw = p.credit.title + subtitle
      let clipped = raw.count > 30 ? String(raw.prefix(29)) + "…" : raw
      let header = m.addItem(withTitle: clipped, action: nil, keyEquivalent: "")
      header.isEnabled = false
      header.toolTip = raw
      if let art = p.artworkImage?.copy() as? NSImage {
        art.size = NSSize(width: 16, height: 16)
        art.isTemplate = false
        header.image = art
      }
      m.addItem(.separator())
    } else if !p.spotifyRunning {
      m.addItem(.sectionHeader(title: "Spotify не запущен"))
      m.addItem(.separator())
    }

    add("Открыть Spotify", #selector(menuOpenSpotify), image: PillBrand.spotifyIcon(size: 16))
    add(
      p.streamDisplayActive ? "Стрим включён…" : "Включить стрим…",
      #selector(menuOpenStream),
      image: NSImage(
        systemSymbolName: "dot.radiowaves.left.and.right", accessibilityDescription: nil),
      checked: p.streamDisplayActive
    )
    m.addItem(.separator())
    add("Настройки…", #selector(menuSettings), key: ",")
    add("Завершить Pill", #selector(menuQuit), key: "q")
    return m
  }

  @objc private func menuOpenSpotify() { p.openSpotify() }
  @objc private func menuOpenStream() { openStreamModal() }
  @objc private func menuSettings() { openSettings() }
  @objc private func menuQuit() { NSApp.terminate(nil) }
}
