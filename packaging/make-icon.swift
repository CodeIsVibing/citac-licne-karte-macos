// Draws the 1024x1024 app icon: an ID card with a chip on a blue squircle.
// Usage: swift packaging/make-icon.swift out.png
import AppKit

let S: CGFloat = 1024
let img = NSImage(size: NSSize(width: S, height: S))
img.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext

// Squircle background (macOS grid: 824pt body, centered)
let body = NSRect(x: 100, y: 100, width: 824, height: 824)
let bg = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: NSColor.black.withAlphaComponent(0.25).cgColor)
NSColor(red: 0.10, green: 0.33, blue: 0.80, alpha: 1).setFill()
bg.fill()
ctx.restoreGState()
NSGradient(starting: NSColor(red: 0.22, green: 0.52, blue: 0.98, alpha: 1),
           ending: NSColor(red: 0.07, green: 0.27, blue: 0.72, alpha: 1))!.draw(in: bg, angle: -90)

// Card
let card = NSRect(x: 200, y: 300, width: 624, height: 410)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 30, color: NSColor.black.withAlphaComponent(0.30).cgColor)
NSColor.white.setFill()
NSBezierPath(roundedRect: card, xRadius: 46, yRadius: 46).fill()
ctx.restoreGState()

// Chip
let chip = NSRect(x: 258, y: 450, width: 150, height: 118)
NSGradient(starting: NSColor(red: 0.98, green: 0.82, blue: 0.42, alpha: 1),
           ending: NSColor(red: 0.85, green: 0.62, blue: 0.20, alpha: 1))!
    .draw(in: NSBezierPath(roundedRect: chip, xRadius: 22, yRadius: 22), angle: -90)
NSColor(red: 0.70, green: 0.50, blue: 0.15, alpha: 0.7).setStroke()
for y in [489.0, 529.0] {
    let p = NSBezierPath(); p.lineWidth = 6
    p.move(to: NSPoint(x: chip.minX, y: y)); p.line(to: NSPoint(x: chip.maxX, y: y)); p.stroke()
}
let v = NSBezierPath(); v.lineWidth = 6
v.move(to: NSPoint(x: chip.midX, y: chip.minY)); v.line(to: NSPoint(x: chip.midX, y: chip.maxY)); v.stroke()

// Text lines
NSColor(red: 0.80, green: 0.85, blue: 0.93, alpha: 1).setFill()
for (y, w) in [(590.0, 300.0), (520.0, 250.0), (450.0, 280.0), (380.0, 190.0)] {
    NSBezierPath(roundedRect: NSRect(x: 460, y: y, width: w, height: 34), xRadius: 17, yRadius: 17).fill()
}
img.unlockFocus()

let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
