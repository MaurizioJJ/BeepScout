import AppKit

/// The menu-bar icon: a magnifier with sound bars in the lens. 18×18 pt
/// template image, redrawn per scale, so it is sharp at @1x and @2x.
enum MenuBarGlyph {
  static func image() -> NSImage {
    let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
      NSColor.black.set()
      let lens = NSBezierPath(ovalIn: NSRect(x: 1.75, y: 4.75, width: 11.5, height: 11.5))
      lens.lineWidth = 1.5
      lens.stroke()
      line(from: NSPoint(x: 12.3, y: 5.7), to: NSPoint(x: 15.9, y: 2.1), width: 2.25)
      line(from: NSPoint(x: 5, y: 9.5), to: NSPoint(x: 5, y: 11.5), width: 1.4)
      line(from: NSPoint(x: 7.5, y: 7.9), to: NSPoint(x: 7.5, y: 13.1), width: 1.4)
      line(from: NSPoint(x: 10, y: 9.1), to: NSPoint(x: 10, y: 11.9), width: 1.4)
      return true
    }
    image.isTemplate = true
    image.accessibilityDescription = "BeepScout"
    return image
  }

  private static func line(from start: NSPoint, to end: NSPoint, width: CGFloat) {
    let path = NSBezierPath()
    path.move(to: start)
    path.line(to: end)
    path.lineWidth = width
    path.lineCapStyle = .round
    path.stroke()
  }
}
