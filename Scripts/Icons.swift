import Cocoa

@main struct Icons {
  static func write(_ image: NSImage, _ pixels: Int, _ file: String) throws {
    let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
      bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
    NSGraphicsContext.restoreGraphicsState()
    try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: file))
  }
  static func main() throws {
    let mark = Mark(rawValue: CommandLine.arguments.dropFirst().first ?? "") ?? Mark.appMark
    for variant in Mark.allCases {
      try write(variant.image(side: 256, app: true), 256, ".build/\(variant.rawValue).png")
      try write(variant.image(side: 18), 36, ".build/\(variant.rawValue)-menu.png")
    }
    for size in [16, 32, 128, 256, 512] {
      for scale in [1, 2] {
        let suffix = scale == 1 ? "" : "@2x"
        try write(
          mark.image(side: CGFloat(size * scale), app: true), size * scale,
          ".build/Lynx.iconset/icon_\(size)x\(size)\(suffix).png")
      }
    }
  }
}
