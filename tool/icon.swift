// Draws the app icon in every size:  swift tool/icon.swift macos/Runner/Assets.xcassets/AppIcon.appiconset
import AppKit

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
  CGColor(
    srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
    blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func gradient(_ colors: [CGColor]) -> CGGradient {
  CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: nil)!
}

/// A piece of the ring from one angle to another, in degrees clockwise from the top.
func piece(_ c: CGPoint, _ radius: CGFloat, _ width: CGFloat, _ from: CGFloat, _ to: CGFloat) -> CGPath {
  let arc = CGMutablePath()
  arc.addArc(
    center: c, radius: radius, startAngle: (90 - from) * .pi / 180,
    endAngle: (90 - to) * .pi / 180, clockwise: true)
  return arc.copy(strokingWithWidth: width, lineCap: .butt, lineJoin: .round, miterLimit: 1)
}

func draw(_ pixels: Int) -> Data {
  let g = CGContext(
    data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  g.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)

  // Apple's grid: an 824 square with round corners, and room for its shadow.
  let box = CGRect(x: 100, y: 100, width: 824, height: 824)
  let shape = CGPath(roundedRect: box, cornerWidth: 186, cornerHeight: 186, transform: nil)
  g.saveGState()
  g.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: color(0x000000, 0.35))
  g.addPath(shape)
  g.setFillColor(color(0x2B1F63))
  g.fillPath()
  g.restoreGState()

  g.saveGState()
  g.addPath(shape)
  g.clip()
  g.drawLinearGradient(
    gradient([color(0x4B32A8), color(0x2B1F63), color(0x17122F)]),
    start: CGPoint(x: 250, y: 924), end: CGPoint(x: 780, y: 100),
    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
  let c = CGPoint(x: 512, y: 512)
  g.drawRadialGradient(
    gradient([color(0x8B6CFF, 0.55), color(0x8B6CFF, 0)]), startCenter: c, startRadius: 0,
    endCenter: c, endRadius: 460, options: [])
  g.restoreGState()

  // The disk, and the piece that leaves it.
  let radius: CGFloat = 212, width: CGFloat = 124
  func fill(_ path: CGPath, _ colors: [CGColor], _ glow: CGColor) {
    g.saveGState()
    g.setShadow(offset: .zero, blur: 40, color: glow)
    g.addPath(path)
    g.setFillColor(colors[1])
    g.fillPath()
    g.restoreGState()
    g.saveGState()
    g.addPath(path)
    g.clip()
    let b = path.boundingBox
    g.drawLinearGradient(
      gradient(colors), start: CGPoint(x: b.minX, y: b.maxY), end: CGPoint(x: b.maxX, y: b.minY),
      options: [])
    g.restoreGState()
  }
  fill(piece(c, radius, width, 88, 362), [color(0xC9B8FF), color(0x8B6CFF)], color(0x8B6CFF, 0.6))
  let out = CGPoint(x: c.x + 46, y: c.y + 46)
  fill(piece(out, radius, width, 8, 82), [color(0xF5A3E8), color(0xD648C8)], color(0xE07BF2, 0.7))

  let image = NSBitmapImageRep(cgImage: g.makeImage()!)
  return image.representation(using: .png, properties: [:])!
}

let folder = CommandLine.arguments[1]
for size in [16, 32, 64, 128, 256, 512, 1024] {
  try! draw(size).write(to: URL(fileURLWithPath: "\(folder)/app_icon_\(size).png"))
}
