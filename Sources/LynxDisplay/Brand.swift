import Cocoa

/// Original monochrome marks. A 36-unit grid keeps the menu variants aligned to Retina pixels.
enum Mark: String, CaseIterable {
  case lynx = "Lynx"
  case split = "Split"
  case offset = "Offset"
  case horizon = "Horizon"

  static let appMark: Mark = .lynx
  static var chosen: Mark {
    Mark(rawValue: UserDefaults.standard.string(forKey: "glyph") ?? "") ?? appMark
  }

  /// The bottom edge of the screen and the seated lynx share a single contour.
  /// The cutout is transparent so the template also works on a dark menu bar.
  private static func seatedLynx(small: Bool) -> NSBezierPath {
    let path = NSBezierPath()
    path.windingRule = .evenOdd
    func move(_ x: CGFloat, _ y: CGFloat) { path.move(to: NSPoint(x: x, y: y)) }
    func line(_ x: CGFloat, _ y: CGFloat) { path.line(to: NSPoint(x: x, y: y)) }
    func curve(
      _ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ x: CGFloat, _ y: CGFloat
    ) {
      path.curve(
        to: NSPoint(x: x, y: y), controlPoint1: NSPoint(x: x1, y: y1),
        controlPoint2: NSPoint(x: x2, y: y2))
    }
    if small {
      // Two device pixels at 2x, plus a wider gap between the ears.
      path.appendRoundedRect(NSRect(x: 0, y: 6, width: 36, height: 24), xRadius: 3, yRadius: 3)
      move(4, 8)
      line(32, 8)
      curve(33.2, 8, 34, 8.8, 34, 10)
      line(34, 26)
      curve(34, 27, 33.4, 28, 32, 28)
      curve(34, 25, 32.4, 23.6, 30.7, 25.5)
      curve(30.7, 21.6, 29.2, 19.6, 26, 17.7)
      curve(24.6, 16.8, 24.5, 14, 25.7, 10.6)
      line(22.9, 13.5)
      line(22.0, 13.5)
      line(22.0, 10.6)
      curve(20.9, 11.6, 20.4, 12.6, 20.1, 14)
      line(18.2, 15.9)
      curve(18, 17.1, 18.8, 17.8, 20.1, 18)
      curve(19.2, 21.2, 21.8, 22.4, 21, 26.5)
      curve(19.9, 26.5, 19.5, 27.1, 19.5, 28)
      line(4, 28)
      curve(2.8, 28, 2, 27.2, 2, 26)
      line(2, 10)
      curve(2, 8.8, 2.8, 8, 4, 8)
      path.close()
    } else {
      path.appendRoundedRect(NSRect(x: 0, y: 0, width: 464, height: 308), xRadius: 38, yRadius: 38)
      move(38, 16)
      line(426, 16)
      curve(438.2, 16, 448, 25.8, 448, 38)
      line(448, 270)
      curve(448, 281, 441, 290, 430, 292)
      // Short tail, rounded haunch and shoulder.
      curve(444, 280, 449, 256, 434, 253)
      curve(427, 251, 421, 255, 416, 264)
      curve(419, 226, 406, 192, 379, 171)
      curve(358, 155, 340, 156, 335, 127)
      curve(331, 104, 331, 89, 343, 72)
      // The tufted ears and forehead.
      curve(332, 79, 325, 90, 317, 102)
      line(309, 102)
      curve(306, 93, 308, 81, 315, 71)
      curve(302, 81, 297, 94, 295, 107)
      curve(288, 111, 284, 114, 282, 123)
      curve(279, 128, 272, 130, 273, 137)
      curve(276, 149, 281, 154, 293, 154)
      // Chin, chest and front paw on the frame.
      curve(299, 167, 283, 179, 298, 214)
      curve(306, 231, 305, 247, 303, 271)
      curve(292, 272, 285, 277, 286, 292)
      line(38, 292)
      curve(25.8, 292, 16, 282.2, 16, 270)
      line(16, 38)
      curve(16, 25.8, 25.8, 16, 38, 16)
      path.close()
      let s: CGFloat = 36 / 464
      path.transform(
        using: AffineTransform(m11: s, m12: 0, m21: 0, m22: s, tX: 0, tY: (36 - 308 * s) / 2))
    }
    return path
  }

  private func shape(small: Bool) -> NSBezierPath {
    let ink = NSBezierPath()
    ink.windingRule = .evenOdd
    func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ radius: CGFloat = 0) {
      let box = NSRect(x: x, y: y, width: w, height: h)
      if radius == 0 {
        ink.appendRect(box)
      } else {
        ink.appendRoundedRect(box, xRadius: radius, yRadius: radius)
      }
    }
    func polygon(_ positions: [(CGFloat, CGFloat)]) {
      for (i, pos) in positions.enumerated() {
        let point = NSPoint(x: pos.0, y: pos.1)
        if i == 0 { ink.move(to: point) } else { ink.line(to: point) }
      }
      ink.close()
    }
    switch self {
    case .lynx: return Self.seatedLynx(small: small)
    case .split:
      // A test pattern split by a single diagonal, on a low desktop stand.
      let edge: CGFloat = small ? 3 : 2.45
      rect(1, 4, 34, 23, small ? 3 : 2.1)
      polygon([(1 + edge, 4 + edge), (35 - edge, 4 + edge), (1 + edge, 27 - edge)])
      rect(11, 29, 14, small ? 3 : 2.4, 0.5)
    case .offset:
      // Two open right angles meet around a second window. The lower corner is the L.
      polygon([(2, 10), (small ? 6 : 5.5, 10), (small ? 6 : 5.5, 27), (26, 27), (26, 31), (2, 31)])
      rect(9, 5, 25, 19, 0.75)
      let edge: CGFloat = small ? 4 : 3.5
      rect(9 + edge, 5 + edge, 25 - 2 * edge, 19 - 2 * edge)
    case .horizon:
      // One continuous upper semicircle and three scan lines.
      let disk = NSBezierPath()
      disk.move(to: NSPoint(x: 2, y: 17))
      disk.curve(
        to: NSPoint(x: 18, y: 2), controlPoint1: NSPoint(x: 2.5, y: 8.65),
        controlPoint2: NSPoint(x: 9.4, y: 2))
      disk.curve(
        to: NSPoint(x: 34, y: 17), controlPoint1: NSPoint(x: 26.6, y: 2),
        controlPoint2: NSPoint(x: 33.5, y: 8.65))
      disk.close()
      ink.append(disk)
      rect(2, 19, 32, 3.5)
      rect(4.5, 24.5, 27, 3.5)
      rect(10, 30, 16, 3.3)
    }
    return ink
  }

  func image(side: CGFloat = 18, app: Bool = false) -> NSImage {
    let icon = NSImage(size: NSSize(width: side, height: side), flipped: true) { _ in
      NSGraphicsContext.saveGraphicsState()
      defer { NSGraphicsContext.restoreGraphicsState() }
      let transform = NSAffineTransform()
      let margin = app ? side * 0.054 : 0
      transform.translateX(by: margin, yBy: margin)
      transform.scale(by: (side - 2 * margin) / 36)
      transform.concat()
      let path = self.shape(small: !app || side < 48)
      // A fine paper-coloured edge keeps the standalone mark legible over dark wallpapers.
      if app {
        NSColor(white: 0.978, alpha: 1).setStroke()
        path.lineWidth = side < 48 ? 1.6 : 0.95
        path.lineJoinStyle = .round
        path.stroke()
      }
      (app ? NSColor(white: 0.108, alpha: 1) : NSColor.black).setFill()
      path.fill()
      return true
    }
    icon.isTemplate = !app
    icon.accessibilityDescription = "LynxDisplay"
    return icon
  }
}
