import AppKit

/// Gemeinsames Motiv von App- und Menüleisten-Symbol: links ein halbes Haus mit Ast und Knoten,
/// rechts ein halbes Gesicht. build-app.sh übersetzt diese Datei zusammen mit IconRenderer/main.swift.
struct IconMotif {
    let rect: CGRect
    let lineWidth: CGFloat
    /// Kleine Größen: gefüllter statt offener Knoten.
    let small: Bool

    private var house: NSBezierPath {
        let k = rect.width, path = NSBezierPath()
        path.move(to: point(0.5, 1))
        path.appendArc(from: point(0, 0.5), to: point(0, 0), radius: 0.10 * k)
        path.appendArc(from: point(0, 0), to: point(0.5, 0), radius: 0.10 * k)
        path.line(to: point(0.5, 0))
        return path
    }

    private var face: NSBezierPath {
        let k = rect.width, path = NSBezierPath()
        path.move(to: point(0.5, 1))
        path.appendArc(from: point(1, 1), to: point(1, 0), radius: 0.20 * k)
        path.appendArc(from: point(1, 0), to: point(0.5, 0), radius: 0.20 * k)
        path.line(to: point(0.5, 0))
        return path
    }

    func drawLeft() {
        stroke(house)
        stroke(line(point(0.5, 1), point(0.5, 0)))
        let radius = (small ? 0.075 : 0.08) * rect.width
        let start = point(0.5, 0.14), node = point(0.235, 0.44)
        let length = hypot(node.x - start.x, node.y - start.y)
        stroke(line(start, CGPoint(x: node.x - (node.x - start.x) / length * radius,
                                   y: node.y - (node.y - start.y) / length * radius)))
        let ring = NSBezierPath(ovalIn: CGRect(x: node.x - radius, y: node.y - radius, width: 2 * radius, height: 2 * radius))
        if small { ring.fill() } else { stroke(ring) }
    }

    func drawRight() {
        stroke(face)
        stroke(line(point(0.5, 1), point(0.5, 0)))
        stroke(line(point(0.745, 0.72), point(0.745, 0.60)))
        let smile = NSBezierPath()
        smile.move(to: point(0.5, 0.275))
        smile.curve(to: point(0.82, 0.39), controlPoint1: point(0.62, 0.275), controlPoint2: point(0.74, 0.31))
        stroke(smile)
    }

    /// Einfarbig mit transparentem Grund; macOS färbt es passend zur Menüleiste.
    static func menuBarImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { bounds in
            NSColor.black.set()
            let motif = IconMotif(rect: bounds.insetBy(dx: 1.5, dy: 1.5), lineWidth: 1.4, small: true)
            motif.drawLeft()
            motif.drawRight()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Mac2MQTT-HA"
        return image
    }

    private func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
    }

    private func line(_ from: CGPoint, _ to: CGPoint) -> NSBezierPath {
        let path = NSBezierPath()
        path.move(to: from)
        path.line(to: to)
        return path
    }

    private func stroke(_ path: NSBezierPath) {
        path.lineWidth = lineWidth
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.stroke()
    }
}
