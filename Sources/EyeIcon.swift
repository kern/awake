import AppKit

/// Awake's mark: an open eye when on, a closed one with lashes when off.
enum EyeIcon {
    static func menuBar(isOn: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { _ in
            draw(isOn: isOn, color: .black)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = isOn ? "Awake is on" : "Awake is off"
        return image
    }

    /// Draws in a 20 x 18 canvas.
    static func draw(isOn: Bool, color: NSColor) {
        color.set()
        isOn ? drawOpen() : drawClosed()
    }

    private static func drawOpen() {
        let left = NSPoint(x: 1.5, y: 9), right = NSPoint(x: 18.5, y: 9)
        let outline = NSBezierPath()
        outline.move(to: left)
        outline.curve(to: right, controlPoint1: NSPoint(x: 5.5, y: 16.4), controlPoint2: NSPoint(x: 14.5, y: 16.4))
        outline.curve(to: left, controlPoint1: NSPoint(x: 14.5, y: 1.6), controlPoint2: NSPoint(x: 5.5, y: 1.6))
        outline.close()
        outline.lineWidth = 1.5
        outline.lineJoinStyle = .round
        outline.stroke()

        // Iris with a round glint cut out of its upper right.
        let iris = NSBezierPath(ovalIn: NSRect(x: 6.9, y: 5.9, width: 6.2, height: 6.2))
        iris.append(NSBezierPath(ovalIn: NSRect(x: 10.1, y: 9.1, width: 1.9, height: 1.9)))
        iris.windingRule = .evenOdd
        iris.fill()
    }

    private static func drawClosed() {
        let path = NSBezierPath()
        path.move(to: NSPoint(x: 1.8, y: 10.6))
        path.curve(to: NSPoint(x: 18.2, y: 10.6), controlPoint1: NSPoint(x: 5.6, y: 5), controlPoint2: NSPoint(x: 14.4, y: 5))
        for (from, to) in [((4.4, 8.1), (3.0, 5.7)), ((8.1, 6.6), (7.5, 3.9)),
                           ((11.9, 6.6), (12.5, 3.9)), ((15.6, 8.1), (17.0, 5.7))] {
            path.move(to: NSPoint(x: from.0, y: from.1))
            path.line(to: NSPoint(x: to.0, y: to.1))
        }
        path.lineWidth = 1.5
        path.lineCapStyle = .round
        path.stroke()
    }
}
