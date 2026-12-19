import AppKit

// Zeichnet das App-Symbol in allen Größen. Aufruf durch build-app.sh: render-icon <Iconset-Ordner>

func hex(_ value: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(value >> 16 & 255) / 255, green: CGFloat(value >> 8 & 255) / 255,
            blue: CGFloat(value & 255) / 255, alpha: 1)
}

func clipped(to rect: CGRect, _ body: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    rect.clip()
    body()
    NSGraphicsContext.restoreGraphicsState()
}

func drawIcon(pixels: Int) {
    let size = CGFloat(pixels), unit = size / 1024, small = pixels <= 40
    // Apples Raster: Kachel mit 824 von 1024 Punkten, der Rand bleibt transparent.
    let tileRect = CGRect(x: 0, y: 0, width: size, height: size).insetBy(dx: 100 * unit, dy: 100 * unit)
    let tile = NSBezierPath(roundedRect: tileRect, xRadius: 186 * unit, yRadius: 186 * unit)
    let left = CGRect(x: 0, y: 0, width: size / 2, height: size)
    let right = left.offsetBy(dx: size / 2, dy: 0)

    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = .black.withAlphaComponent(0.35)
    shadow.shadowBlurRadius = 24 * unit
    shadow.shadowOffset = CGSize(width: 0, height: -10 * unit)
    shadow.set()
    hex(0xE6E9EE).setFill()
    tile.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGradient(starting: hex(0xF4F4F5), ending: hex(0xD9E2EB))!.draw(in: tile, angle: -90)
    clipped(to: left) {
        hex(0x18BCF2).setFill()
        tile.fill()
    }
    NSColor.black.withAlphaComponent(0.15).setStroke()
    tile.lineWidth = max(3 * unit, 0.5)
    tile.stroke()

    let inset = (small ? 130 : 160) * unit
    let rect = tileRect.insetBy(dx: inset, dy: inset)
    let motif = IconMotif(rect: rect, lineWidth: (small ? 0.095 : 0.072) * rect.width, small: small)
    clipped(to: left) {
        NSColor.white.set()
        motif.drawLeft()
    }
    clipped(to: right) {
        hex(0x12324A).set()
        motif.drawRight()
    }
}

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        // Festes Bitmap statt NSImage.lockFocus: das lieferte auf Retina-Macs die doppelte Pixelzahl.
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?
                .retagging(with: .sRGB),
              let context = NSGraphicsContext(bitmapImageRep: rep) else {
            fputs("No graphics context\n", stderr)
            exit(1)
        }
        NSGraphicsContext.current = context
        drawIcon(pixels: pixels)
        context.flushGraphics()
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try rep.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
    }
}
