import AppKit
import ImageIO
import UniformTypeIdentifiers

// The source mark uses absolute move, cubic and close commands in a 1080 pt canvas.
func path(_ filename: String) throws -> CGPath {
  let svg = try String(contentsOfFile: filename, encoding: .utf8)
  let data = svg.components(separatedBy: "d=\"").last!.components(separatedBy: "\"").first!
  let tokens = data.matches(of: /[MCZ]|-?[0-9]+(?:\.[0-9]+)?/).map { String($0.output) }
  var i = 0
  func take() -> String {
    defer { i += 1 }
    return tokens[i]
  }
  func point() -> CGPoint { CGPoint(x: Double(take())!, y: Double(take())!) }
  let p = CGMutablePath()
  while i < tokens.count {
    switch take() {
    case "M": p.move(to: point())
    case "C":
      let a = point()
      let b = point()
      let end = point()
      p.addCurve(to: end, control1: a, control2: b)
    case "Z": p.closeSubpath()
    default: fatalError("Unexpected path command")
    }
  }
  return p
}
let logo = try path("Brand/AppIcon.icon/Assets/mark.svg")
let space = CGColorSpace(name: CGColorSpace.sRGB)!
func png(_ file: String, _ w: Int, _ h: Int, _ draw: (CGContext) -> Void) {
  let g = CGContext(
    data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  g.setAllowsAntialiasing(true)
  g.setShouldAntialias(true)
  g.translateBy(x: 0, y: CGFloat(h))
  g.scaleBy(x: 1, y: -1)
  draw(g)
  let dest = CGImageDestinationCreateWithURL(
    URL(fileURLWithPath: file) as CFURL, UTType.png.identifier as CFString, 1, nil)!
  CGImageDestinationAddImage(dest, g.makeImage()!, nil)
  precondition(CGImageDestinationFinalize(dest))
}
let lime = CGColor(colorSpace: space, components: [233.0 / 255, 1, 0, 1])!
let black = CGColor(gray: 0, alpha: 1)
func mark(_ p: CGPath, context g: CGContext, center: CGPoint, width: CGFloat, ink: CGColor = black)
{
  let box = p.boundingBoxOfPath
  let scale = width / box.width
  g.translateBy(x: center.x, y: center.y)
  g.scaleBy(x: scale, y: scale)
  g.translateBy(x: -box.midX, y: -box.midY)
  g.setFillColor(ink)
  g.addPath(p)
  g.fillPath(using: .evenOdd)
}
let output = CommandLine.arguments[1]
func emitApp() throws {
  for size in [16, 32, 128, 256, 512] {
    for multiplier in [1, 2] {
      let n = size * multiplier
      let name = "icon_\(size)x\(size)" + (multiplier == 2 ? "@2x" : "") + ".png"
      png(output + "/Pill.iconset/" + name, n, n) { g in
        g.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
        let rect = CGRect(x: 100, y: 100, width: 824, height: 824)
        let shape = CGPath(roundedRect: rect, cornerWidth: 185, cornerHeight: 185, transform: nil)
        g.saveGState()
        g.setShadow(
          offset: CGSize(width: 0, height: -10), blur: 18, color: CGColor(gray: 0, alpha: 0.23))
        g.setFillColor(CGColor(gray: 0.032, alpha: 1))
        g.addPath(shape)
        g.fillPath()
        g.restoreGState()
        g.setStrokeColor(CGColor(gray: 1, alpha: 0.12))
        g.setLineWidth(2)
        g.addPath(shape)
        g.strokePath()
        mark(
          logo, context: g, center: CGPoint(x: 512, y: 512),
          width: 824 * (size <= 32 ? 0.74 : logo.boundingBoxOfPath.width / 1080),
          ink: lime)
      }
    }
  }
  func chunk(_ type: String, _ bytes: Data) -> Data {
    var length = UInt32(bytes.count + 8).bigEndian
    return Data(type.utf8) + withUnsafeBytes(of: &length) { Data($0) } + bytes
  }
  let types = ["icp4", "ic11", "icp5", "ic12", "ic07", "ic13", "ic08", "ic14", "ic09", "ic10"]
  var pages = Data()
  for (i, n) in [16, 32, 128, 256, 512].enumerated() {
    for v in 0...1 {
      let name = "icon_\(n)x\(n)" + (v == 1 ? "@2x" : "") + ".png"
      let data = try Data(contentsOf: URL(fileURLWithPath: output + "/Pill.iconset/" + name))
      pages.append(chunk(types[2 * i + v], data))
    }
  }
  let result = chunk("icns", pages)
  precondition(NSImage(data: result) != nil)
  try result.write(
    to: URL(fileURLWithPath: output + "/AppIcon.icns"),
    options: .atomic)
}
if CommandLine.arguments.contains("--fallback") { try emitApp() }
for scale in [1, 2, 3] {
  let s = CGFloat(scale)
  png(output + "/PillMenu" + (scale == 1 ? "" : "@\(scale)x") + ".png", 20 * scale, 18 * scale) {
    g in
    mark(logo, context: g, center: CGPoint(x: 10 * s, y: 9 * s), width: 19 * s)
  }
}
