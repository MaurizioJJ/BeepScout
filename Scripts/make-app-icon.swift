// Usage: swift <this file> out.png [A|B]   -> 1024x1024 PNG, variant B by default (the chosen one).
// Core Graphics / NSBezierPath only: no SF Symbols, no outside artwork.
import AppKit

let args = CommandLine.arguments
guard args.count >= 2 else { fputs("usage: swift \(args[0]) out.png [A|B]\n", stderr); exit(2) }
let variant = args.count > 2 ? args[2].uppercased() : "B"

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024,
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
let gc = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = gc

/// Apple icon grid: an 824 px body centred on the 1024 px canvas; the margin holds the shadow.
let body = NSRect(x: 100, y: 100, width: 824, height: 824)

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}
func white(_ alpha: CGFloat) -> NSColor { NSColor(white: 1, alpha: alpha) }
func pt(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: y) }
/// A point at `angle` degrees (0 = right, 90 = up) and `distance` from `centre`.
func polar(_ centre: NSPoint, _ distance: CGFloat, _ angle: CGFloat) -> NSPoint {
    pt(centre.x + distance * cos(angle * .pi / 180), centre.y + distance * sin(angle * .pi / 180))
}

/// Continuous-corner "squircle" (superellipse, exponent 5 ~ Apple's 185 px corner on 824 px).
func squircle(_ r: NSRect) -> NSBezierPath {
    let path = NSBezierPath()
    for step in 0..<720 {
        let t = CGFloat(step) / 720 * 2 * .pi
        let c = cos(t), s = sin(t)
        let point = pt(r.midX + r.width / 2 * (c < 0 ? -1 : 1) * pow(abs(c), 0.4),
                       r.midY + r.height / 2 * (s < 0 ? -1 : 1) * pow(abs(s), 0.4))
        if step == 0 { path.move(to: point) } else { path.line(to: point) }
    }
    path.close()
    return path
}
func circle(_ centre: NSPoint, _ radius: CGFloat) -> NSBezierPath {
    NSBezierPath(ovalIn: NSRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2))
}
func arc(_ centre: NSPoint, _ radius: CGFloat, from: CGFloat, to: CGFloat, width: CGFloat) -> NSBezierPath {
    let path = NSBezierPath()
    path.appendArc(withCenter: centre, radius: radius, startAngle: from, endAngle: to, clockwise: from > to)
    path.lineWidth = width
    path.lineCapStyle = .round
    return path
}
func line(_ a: NSPoint, _ b: NSPoint, width: CGFloat) -> NSBezierPath {
    let path = NSBezierPath()
    path.move(to: a); path.line(to: b)
    path.lineWidth = width
    path.lineCapStyle = .round
    return path
}
func shadowed(blur: CGFloat, dy: CGFloat, color: NSColor, _ draw: () -> Void) {
    gc.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowBlurRadius = blur
    shadow.shadowOffset = NSSize(width: 0, height: dy)
    shadow.shadowColor = color
    shadow.set()
    draw()
    gc.restoreGraphicsState()
}
func clipped(_ path: NSBezierPath, _ draw: () -> Void) {
    gc.saveGraphicsState()
    path.addClip()
    draw()
    gc.restoreGraphicsState()
}
func glow(_ centre: NSPoint, _ radius: CGFloat, _ color: NSColor) {
    NSGradient(colors: [color, color.withAlphaComponent(0)])!
        .draw(fromCenter: centre, radius: 0, toCenter: centre, radius: radius, options: [])
}

/// The tile: drop shadow, top-to-bottom gradient, a soft light from above, a darker foot, a glass rim.
func tile(_ colors: [NSColor]) {
    let shape = squircle(body)
    shadowed(blur: 26, dy: -12, color: NSColor(white: 0, alpha: 0.32)) { colors.last!.setFill(); shape.fill() }
    NSGradient(colors: colors)!.draw(in: shape, angle: -90)
    clipped(shape) {
        glow(pt(512, 1010), 640, white(0.20))
        NSGradient(colors: [NSColor(white: 0, alpha: 0.16), NSColor(white: 0, alpha: 0)])!
            .draw(in: NSRect(x: 100, y: 100, width: 824, height: 280), angle: 90)
        white(0.14).setStroke()
        shape.lineWidth = 10   // half is clipped away: a 5 px inner rim
        shape.stroke()
    }
}

func finish() {
    gc.flushGraphics()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[1]))
}

// BeepScout. A: a magnifier that has found a sound (level bars in the lens).
//            B: a sonar screen, one bright blip = the app that made the sound.
if variant == "B" {
    tile([rgb(0x9A6BFF), rgb(0x43189F)])
    let centre = pt(512, 512)
    let sweep = NSBezierPath()
    sweep.move(to: centre)
    sweep.appendArc(withCenter: centre, radius: 330, startAngle: 100, endAngle: 38, clockwise: true)
    sweep.close()
    NSGradient(colors: [white(0.02), white(0.30)])!.draw(in: sweep, angle: -30)
    for (index, radius) in [160.0, 300.0].enumerated() {
        arc(centre, CGFloat(radius), from: 0, to: 360, width: 54).strokeWith(white(0.95 - CGFloat(index) * 0.4))
    }
    NSColor.white.setFill(); circle(centre, 58).fill()
    let blip = polar(centre, 300, 38)
    glow(blip, 150, rgb(0xFFD84A, 0.75))
    shadowed(blur: 16, dy: -6, color: NSColor(white: 0, alpha: 0.3)) { rgb(0xFFD84A).setFill(); circle(blip, 66).fill() }
    glow(pt(blip.x - 18, blip.y + 20), 40, white(0.7))
} else {
    tile([rgb(0xFF8A4C), rgb(0xE5266F)])
    let lens = pt(462, 566)
    let radius: CGFloat = 228
    shadowed(blur: 30, dy: -16, color: rgb(0x7A0A3A, 0.45)) {
        line(polar(lens, radius + 30, -45), pt(772, 256), width: 92).strokeWith(.white)
        arc(lens, radius, from: 0, to: 360, width: 66).strokeWith(.white)
    }
    white(0.18).setFill(); circle(lens, radius - 30).fill()
    for (offset, height) in [(-104.0, 120.0), (0.0, 250.0), (104.0, 170.0)] {
        let x = lens.x + CGFloat(offset)
        line(pt(x, lens.y - CGFloat(height) / 2), pt(x, lens.y + CGFloat(height) / 2), width: 62).strokeWith(.white)
    }
}
finish()

extension NSBezierPath {
    func strokeWith(_ color: NSColor) { color.setStroke(); stroke() }
}
