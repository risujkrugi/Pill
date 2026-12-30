import AppKit

extension Notification.Name {
  static let pillFindSettings = Notification.Name("Pill.FindSettings")
}

final class PillSettingsWindow: NSWindow {
  override func layoutIfNeeded() {
    super.layoutIfNeeded()
    guard let bar = standardWindowButton(.closeButton)?.superview, let band = bar.superview else {
      return
    }
    let target = NSRect(x: 0, y: frame.height - 48, width: frame.width, height: 48)
    if band.frame != target { band.frame = target }
    if bar.frame != band.bounds { bar.frame = band.bounds }
    for (index, kind) in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton]
      .enumerated()
    {
      guard let button = standardWindowButton(kind) else { continue }
      let origin = NSPoint(x: 18 + CGFloat(index) * 22, y: 48 - 17 - button.frame.height)
      if button.frame.origin != origin { button.setFrameOrigin(origin) }
    }
  }
}
