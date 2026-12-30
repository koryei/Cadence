import AppKit

/// Cadence's logo in one colour: a key with a channel melted into it, so that the
/// opening reads as a C. The same outline as site/brand/logo/mark-ink.svg.
enum Mark {
    /// For the menu bar. macOS picks the colour that suits the bar.
    static func menuBarImage(description: String) -> NSImage {
        let side: CGFloat = 16
        let image = NSImage(size: NSSize(width: side, height: side), flipped: true) { _ in
            let path = outline()
            path.transform(using: AffineTransform(scale: side / 100))
            NSColor.black.setFill()
            path.fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = description
        return image
    }

    /// On a grid of 100 by 100, with the top at zero.
    private static func outline() -> NSBezierPath {
        let path = NSBezierPath()
        func curve(
            _ x: CGFloat, _ y: CGFloat, _ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat
        ) {
            path.curve(
                to: NSPoint(x: x, y: y), controlPoint1: NSPoint(x: x1, y: y1),
                controlPoint2: NSPoint(x: x2, y: y2))
        }
        path.move(to: NSPoint(x: 30, y: 4))
        path.line(to: NSPoint(x: 70, y: 4))
        curve(96, 28, 84, 4, 95, 14)
        curve(86, 40.5, 96, 34, 92, 37.5)
        curve(72.5, 44, 81, 43, 77, 44.5)
        curve(58, 34.5, 66, 43.2, 62.5, 38.5)
        curve(44, 29, 54, 31, 49.5, 29)
        curve(23, 50, 32.5, 29, 23, 38.4)
        curve(44, 71, 23, 61.6, 32.5, 71)
        curve(58, 65.5, 49.5, 71, 54, 69)
        curve(72.5, 56, 62.5, 61.5, 66, 56.8)
        curve(86, 59.5, 77, 55.5, 81, 57)
        curve(96, 72, 92, 62.5, 96, 66)
        curve(70, 96, 95, 86, 84, 96)
        path.line(to: NSPoint(x: 30, y: 96))
        curve(4, 70, 15.6, 96, 4, 84.4)
        path.line(to: NSPoint(x: 4, y: 30))
        curve(30, 4, 4, 15.6, 15.6, 4)
        path.close()
        return path
    }
}
