import AppKit

@MainActor enum PillBrand {
  static let name = "Pill"
  static func spotifyIcon(size: CGFloat) -> NSImage {
    let url =
      NSWorkspace.shared.urlForApplication(withBundleIdentifier: SpotifyBridge.bundleID)
      ?? URL(fileURLWithPath: "/Applications/Spotify.app")
    let icon = NSWorkspace.shared.icon(forFile: url.path)
    let copy = icon.copy() as? NSImage ?? icon
    copy.size = NSSize(width: size, height: size)
    return copy
  }

  static let mark: NSImage = {
    let size = NSSize(width: 20, height: 18)
    let image = NSImage(size: size)
    for suffix in ["", "@2x", "@3x"] {
      guard let url = Bundle.main.url(forResource: "PillMenu" + suffix, withExtension: "png"),
        let data = try? Data(contentsOf: url), let rep = NSBitmapImageRep(data: data)
      else { continue }
      rep.size = size
      image.addRepresentation(rep)
    }
    image.isTemplate = true
    image.accessibilityDescription = name
    return image
  }()
}
