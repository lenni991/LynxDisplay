import Cocoa

@main struct Marks {
  static func main() throws {
    let canvas = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: 1440, pixelsHigh: 502, bitsPerSample: 8,
      samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    canvas.size = NSSize(width: 720, height: 251)
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: canvas)
    func fill(_ grey: CGFloat, _ y: CGFloat, _ height: CGFloat) {
      NSColor(white: grey, alpha: 1).setFill()
      NSRect(x: 0, y: y, width: 720, height: height).fill()
    }
    fill(0.978, 0, 251)
    fill(0.16, 41, 41)
    fill(0.899, 0, 41)
    for (index, mark) in Mark.allCases.enumerated() {
      let x: CGFloat = CGFloat(index) * 180 + 90
      mark.image(side: 106, app: true).draw(in: NSRect(x: x - 53, y: 134, width: 106, height: 106))
      let label = (mark.rawValue as NSString)
      let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 14, weight: .medium),
        .foregroundColor: NSColor(white: 0.13, alpha: 1),
      ]
      label.draw(
        at: NSPoint(x: x - label.size(withAttributes: attrs).width / 2, y: 103),
        withAttributes: attrs)
      let ico = mark.image()
      ico.isTemplate = false
      let inverted = NSImage(size: ico.size, flipped: false) { target in
        ico.draw(in: target)
        NSColor.white.set()
        target.fill(using: .sourceAtop)
        return true
      }
      inverted.draw(in: NSRect(x: x - 9, y: 52.5, width: 18, height: 18))
      ico.draw(in: NSRect(x: x - 9, y: 11.5, width: 18, height: 18))
    }
    try canvas.representation(using: .png, properties: [:])!.write(
      to: URL(fileURLWithPath: "Design/Marks.png"))
  }
}
