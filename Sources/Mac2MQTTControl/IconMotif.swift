import AppKit

/// Gemeinsames Motiv von App- und Menüleisten-Symbol: ein Haus auf dem Bildschirm eines MacBooks.
/// build-app.sh übersetzt diese Datei zusammen mit IconRenderer/main.swift.
struct IconMotif {
    let rect: CGRect
    let lineWidth: CGFloat

    func drawMacBook() {
        let k = rect.width, screen = NSBezierPath()
        screen.move(to: point(0.09, 0.20))
        screen.appendArc(from: point(0.09, 0.93), to: point(0.91, 0.93), radius: 0.10 * k)
        screen.appendArc(from: point(0.91, 0.93), to: point(0.91, 0.20), radius: 0.10 * k)
        screen.line(to: point(0.91, 0.20))
        stroke(screen, width: lineWidth)

        let base = NSBezierPath()
        base.move(to: point(-0.04, 0.10))
        base.line(to: point(1.04, 0.10))
        stroke(base, width: 1.2 * lineWidth)

        let notch = CGRect(origin: point(0.41, 0.865), size: CGSize(width: 0.18 * k, height: 0.075 * k))
        NSBezierPath(roundedRect: notch, xRadius: 0.03 * k, yRadius: 0.03 * k).fill()
    }

    func drawHouse() {
        let house = NSBezierPath()
        house.move(to: point(0.5, 0.74))
        for (x, y) in [(0.27, 0.53), (0.335, 0.53), (0.335, 0.31), (0.665, 0.31), (0.665, 0.53), (0.73, 0.53)] {
            house.line(to: point(x, y))
        }
        house.close()
        house.fill()
        stroke(house, width: 0.045 * rect.width)   // rundet die Ecken ab
    }

    /// Einfarbig mit transparentem Grund; macOS färbt es passend zur Menüleiste.
    static func menuBarImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { bounds in
            NSColor.black.set()
            let motif = IconMotif(rect: bounds.insetBy(dx: 1.7, dy: 1.7), lineWidth: 1.35)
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
