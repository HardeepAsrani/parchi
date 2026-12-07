import AppKit

/// Parchi's chit, as a small black outline for the menu bar. The same shape
/// as the app icon: a slip with a folded corner, a torn bottom edge and two
/// written lines. It's a "template" image, so macOS colours it to match the
/// menu bar (dark or light) like every other menu bar icon.
enum Logo {
    /// The full-colour app icon, loaded from the app's own asset catalog.
    /// (`NSApp.applicationIconImage` asks macOS, which can hand back a cached
    /// generic icon for a build made before the icon existed.)
    static var appIcon: NSImage {
        NSImage(named: "AppIcon") ?? NSApp.applicationIconImage
    }

    static func menuBarImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            let left: CGFloat = 3.5, right: CGFloat = 14.5, top: CGFloat = 16, bottom: CGFloat = 2.5, fold: CGFloat = 3.5

            let paper = NSBezierPath()
            paper.move(to: NSPoint(x: left, y: top))
            paper.line(to: NSPoint(x: right - fold, y: top))
            paper.line(to: NSPoint(x: right, y: top - fold))
            paper.line(to: NSPoint(x: right, y: bottom))
            // The torn edge: a small zigzag back to the left.
            let teeth = 5
            for i in 1...teeth {
                let x = right - CGFloat(i) * (right - left) / CGFloat(teeth)
                paper.line(to: NSPoint(x: x, y: bottom + (i % 2 == 1 ? 1.5 : 0)))
            }
            paper.close()
            paper.lineWidth = 1.4
            paper.lineJoinStyle = .round
            NSColor.black.setStroke()
            paper.stroke()

            // The fold.
            let corner = NSBezierPath()
            corner.move(to: NSPoint(x: right - fold, y: top))
            corner.line(to: NSPoint(x: right - fold, y: top - fold))
            corner.line(to: NSPoint(x: right, y: top - fold))
            corner.lineWidth = 1.2
            corner.lineJoinStyle = .round
            corner.stroke()

            // Two written lines.
            for (y, length) in [(CGFloat(11), CGFloat(6.5)), (CGFloat(7.5), CGFloat(5))] {
                let line = NSBezierPath()
                line.move(to: NSPoint(x: left + 2.5, y: y))
                line.line(to: NSPoint(x: left + 2.5 + length, y: y))
                line.lineWidth = 1.4
                line.lineCapStyle = .round
                line.stroke()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Parchi"
        return image
    }
}
