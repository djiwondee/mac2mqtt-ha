import AppKit

/// The motif shared by the app icon and the menu bar symbol: a house on the screen of a MacBook.
/// build-app.sh compiles this file together with IconRenderer/main.swift.
struct IconMotif {
    let rect: CGRect
    let lineWidth: CGFloat

    // The screen has a laptop's proportions (about 3:2); the house sits in its middle.
    private let screenLeft: CGFloat = 0.03, screenRight: CGFloat = 0.97
    private let screenBottom: CGFloat = 0.24, screenTop: CGFloat = 0.86
    private let baseY: CGFloat = 0.14

    func drawMacBook() {
        let k = rect.width, screen = NSBezierPath()
        screen.move(to: point(screenLeft, screenBottom))
        screen.appendArc(from: point(screenLeft, screenTop), to: point(screenRight, screenTop), radius: 0.09 * k)
        screen.appendArc(from: point(screenRight, screenTop), to: point(screenRight, screenBottom), radius: 0.09 * k)
        screen.line(to: point(screenRight, screenBottom))
        stroke(screen, width: lineWidth)

        let base = NSBezierPath()
        base.move(to: point(-0.06, baseY))
        base.line(to: point(1.06, baseY))
        stroke(base, width: 1.2 * lineWidth)

        let notch = CGRect(origin: point(0.42, screenTop - 0.065), size: CGSize(width: 0.16 * k, height: 0.065 * k))
        NSBezierPath(roundedRect: notch, xRadius: 0.027 * k, yRadius: 0.027 * k).fill()
    }

    func drawHouse() {
        // Drawn in a 0...1 box around its centre, then scaled into the screen.
        let scale: CGFloat = 0.78, centerY = (screenBottom + screenTop - 0.065) / 2
        let outline: [(CGFloat, CGFloat)] = [(0.5, 0.74), (0.27, 0.53), (0.335, 0.53), (0.335, 0.31),
                                             (0.665, 0.31), (0.665, 0.53), (0.73, 0.53)]
        let house = NSBezierPath()
        for (index, (x, y)) in outline.enumerated() {
            let p = point(0.5 + (x - 0.5) * scale, centerY + (y - 0.525) * scale)
            if index == 0 { house.move(to: p) } else { house.line(to: p) }
        }
        house.close()
        house.fill()
        stroke(house, width: 0.045 * scale * rect.width)   // rounds the corners
    }

    /// One colour on a transparent background; macOS tints it to match the menu bar.
    static func menuBarImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { bounds in
            NSColor.black.set()
            let motif = IconMotif(rect: bounds.insetBy(dx: 2.0, dy: 1.7), lineWidth: 1.35)
            motif.drawMacBook()
            motif.drawHouse()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Mac2MQTT-HA"
        return image
    }

    private func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
    }

    private func stroke(_ path: NSBezierPath, width: CGFloat) {
        path.lineWidth = width
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.stroke()
    }
}
