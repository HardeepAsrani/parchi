// Draws Parchi's app icon. Regenerate with:
//   cd design && swift make-app-icon.swift && ./install-app-icon.sh

import AppKit

// Parchi's app icon: a paper chit (folded corner, torn bottom edge, a few
// written lines) on a warm saffron squircle. Drawn at 1024×1024.
let size: CGFloat = 1024
let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext

// macOS icon grid: the shape is 824×824, centred, with ~185 corner radius.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)

// Soft drop shadow under the tile.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: NSColor.black.withAlphaComponent(0.28).cgColor)
ctx.addPath(tilePath); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath()
ctx.restoreGState()

// Saffron gradient background.
ctx.saveGState()
ctx.addPath(tilePath); ctx.clip()
let colors = [NSColor(srgbRed: 1.00, green: 0.72, blue: 0.30, alpha: 1).cgColor,
              NSColor(srgbRed: 0.96, green: 0.42, blue: 0.16, alpha: 1).cgColor] as CFArray
let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 1])!
ctx.drawLinearGradient(gradient, start: CGPoint(x: 200, y: 924), end: CGPoint(x: 824, y: 100), options: [])
ctx.restoreGState()

// The chit, tilted a little.
ctx.saveGState()
ctx.translateBy(x: 512, y: 520)
ctx.rotate(by: -0.14)
let w: CGFloat = 470, h: CGFloat = 560, fold: CGFloat = 96
let left = -w / 2, right = w / 2, top = h / 2, bottom = -h / 2

let paper = CGMutablePath()
paper.move(to: CGPoint(x: left, y: top))
paper.addLine(to: CGPoint(x: right - fold, y: top))
paper.addLine(to: CGPoint(x: right, y: top - fold))
paper.addLine(to: CGPoint(x: right, y: bottom))
// Torn bottom edge: an uneven zigzag back to the left.
let teeth = 11
for i in 1...teeth {
    let x = right - CGFloat(i) * (w / CGFloat(teeth))
    let y = bottom + (i % 2 == 0 ? 0 : 22) + CGFloat((i * 37) % 9)
    paper.addLine(to: CGPoint(x: x, y: y))
}
paper.closeSubpath()

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 30, color: NSColor.black.withAlphaComponent(0.25).cgColor)
ctx.addPath(paper); ctx.setFillColor(NSColor(srgbRed: 1.0, green: 0.975, blue: 0.93, alpha: 1).cgColor); ctx.fillPath()
ctx.restoreGState()

// The folded corner.
let corner = CGMutablePath()
corner.move(to: CGPoint(x: right - fold, y: top))
corner.addLine(to: CGPoint(x: right - fold, y: top - fold + 10))
corner.addQuadCurve(to: CGPoint(x: right, y: top - fold), control: CGPoint(x: right - fold + 6, y: top - fold - 2))
corner.closeSubpath()
ctx.addPath(corner); ctx.setFillColor(NSColor(srgbRed: 0.93, green: 0.86, blue: 0.75, alpha: 1).cgColor); ctx.fillPath()

// Written lines, like a quick note.
ctx.setLineCap(.round)
ctx.setStrokeColor(NSColor(srgbRed: 0.36, green: 0.28, blue: 0.22, alpha: 0.85).cgColor)
ctx.setLineWidth(30)
let lines: [(CGFloat, CGFloat)] = [(150, 290), (60, 330), (-30, 250)]
for (y, length) in lines {
    ctx.move(to: CGPoint(x: left + 70, y: y)); ctx.addLine(to: CGPoint(x: left + 70 + length, y: y)); ctx.strokePath()
}
// A tick on the last line: it got done.
ctx.setStrokeColor(NSColor(srgbRed: 0.20, green: 0.62, blue: 0.35, alpha: 1).cgColor)
ctx.setLineWidth(34)
ctx.move(to: CGPoint(x: left + 95, y: -150))
ctx.addLine(to: CGPoint(x: left + 140, y: -195))
ctx.addLine(to: CGPoint(x: left + 230, y: -100))
ctx.strokePath()
ctx.restoreGState()

image.unlockFocus()
let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "icon-1024.png"))
