import AppKit

/// The motif shared by the app icon and the menu bar symbol: a branch with four nodes on the screen of a MacBook.
/// build-app.sh compiles this file together with IconRenderer/main.swift.
struct IconMotif {
    let rect: CGRect
    let lineWidth: CGFloat

    // The screen has a laptop's proportions (about 3:2); the branch sits in its middle.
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

    /// A stem with two curved twigs and four nodes: devices connected to one another.
    /// - Parameters:
    ///   - small: Thicker lines and larger nodes, so that the shape stays readable in small sizes.
    ///   - shift: Moves the branch to the right, to put the stem on whole pixels.
    func drawBranch(small: Bool, shift: CGFloat = 0) {
        // In units from the middle of the screen, y pointing down.
        let unit: CGFloat = 0.45 / 92
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { point(0.5 + x * unit + shift / rect.width, 0.49 - y * unit) }
        let lines = NSBezierPath()
        lines.move(to: at(0, -34))
        lines.line(to: at(0, 34))
        lines.move(to: at(-32, 4))
        lines.curve(to: at(0, 32), controlPoint1: at(-32, 20), controlPoint2: at(0, 14))
        lines.move(to: at(32, -10))
        lines.curve(to: at(0, 20), controlPoint1: at(32, 8), controlPoint2: at(0, 0))
        stroke(lines, width: (small ? 13 : 10.5) * unit * rect.width)
        let radius = (small ? 13.5 : 11.5) * unit * rect.width
        for node in [at(0, -36), at(32, -12), at(-32, 4), at(0, 36)] {
            NSBezierPath(ovalIn: CGRect(x: node.x - radius, y: node.y - radius, width: 2 * radius, height: 2 * radius)).fill()
        }
    }

    /// One colour on a transparent background; macOS tints it to match the menu bar.
    static func menuBarImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { bounds in
            NSColor.black.set()
            let motif = IconMotif(rect: bounds.insetBy(dx: 2.0, dy: 1.7), lineWidth: 1.35)
            motif.drawMacBook()
            // The stem is about one point wide; half a point to the right puts it on whole pixels without Retina.
            motif.drawBranch(small: true, shift: 0.5)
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
