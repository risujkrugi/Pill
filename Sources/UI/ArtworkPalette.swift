import SwiftUI

enum ArtworkPalette {
  static func extractPalette(from data: Data) -> (
    primary: Color, secondary: Color, highlight: Color
  ) {
    let fallback = (
      Color.white, Color(red: 0.25, green: 0.26, blue: 0.34),
      Color(red: 0.42, green: 0.36, blue: 0.46)
    )
    guard let source = NSImage(data: data),
      let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: 8,
        pixelsHigh: 8,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 32,
        bitsPerPixel: 32
      )
    else { return fallback }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    source.draw(in: NSRect(x: 0, y: 0, width: 8, height: 8))
    NSGraphicsContext.restoreGraphicsState()

    guard let bytes = rep.bitmapData else { return fallback }
    var scored = [(color: NSColor, score: Double)]()
    var rSum = 0.0
    var gSum = 0.0
    var bSum = 0.0
    var count = 0.0

    for i in 0..<64 {
      let off = i * 4
      let r = Double(bytes[off]) / 255.0
      let g = Double(bytes[off + 1]) / 255.0
      let b = Double(bytes[off + 2]) / 255.0
      rSum += r
      gSum += g
      bSum += b
      count += 1
      let ns = NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
      let sat = Double(ns.saturationComponent)
      let bri = Double(ns.brightnessComponent)
      guard bri >= 0.14 && bri <= 0.94 else { continue }
      let score = sat * 1.8 + (1.0 - abs(bri - 0.55))
      if sat > 0.14 {
        scored.append((ns, score))
      }
    }
    scored.sort { $0.score > $1.score }

    let avg =
      count > 0
      ? NSColor(srgbRed: rSum / count, green: gSum / count, blue: bSum / count, alpha: 1)
      : NSColor(srgbRed: 0.35, green: 0.36, blue: 0.44, alpha: 1)
    let primaryNS = scored.first?.color ?? avg

    // Pick a hue-separated secondary (>= 45° away) for richer living mesh gradients.
    let secondaryNS =
      scored.first(where: { cand in
        let diff = abs(cand.color.hueComponent - primaryNS.hueComponent)
        let circ = min(diff, 1.0 - diff)
        return circ >= 0.125
      })?.color
      ?? NSColor(
        hue: fmod(primaryNS.hueComponent + 0.14, 1.0),
        saturation: max(0.28, min(0.75, primaryNS.saturationComponent)),
        brightness: 0.42,
        alpha: 1
      )

    let primary = NSColor(
      hue: primaryNS.hueComponent,
      saturation: max(0.32, min(0.85, primaryNS.saturationComponent)),
      brightness: max(0.42, min(0.82, primaryNS.brightnessComponent)),
      alpha: 1
    )
    let secondary = NSColor(
      hue: secondaryNS.hueComponent,
      saturation: max(0.28, min(0.80, secondaryNS.saturationComponent)),
      brightness: max(0.24, min(0.55, secondaryNS.brightnessComponent)),
      alpha: 1
    )
    let highlight = NSColor(
      hue: primaryNS.hueComponent,
      saturation: max(0.22, min(0.70, primaryNS.saturationComponent * 0.85)),
      brightness: max(0.32, min(0.58, primaryNS.brightnessComponent * 0.72)),
      alpha: 1
    )
    return (Color(nsColor: primary), Color(nsColor: secondary), Color(nsColor: highlight))
  }
}
