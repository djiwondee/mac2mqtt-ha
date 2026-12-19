import AppKit
// Mac2MQTT-Icon: iMac (Vorderansicht) mit Funkwellen, dunkler Hintergrund, Apple-Blau
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon-1024.png"
let S: CGFloat = 1024
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
func c(_ r: CGFloat,_ g: CGFloat,_ b: CGFloat,_ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: r/255, green: g/255, blue: b/255, alpha: a) }
func rr(_ r: CGRect,_ rad: CGFloat) -> CGPath { CGPath(roundedRect: r, cornerWidth: rad, cornerHeight: rad, transform: nil) }
func grad(_ path: CGPath, _ cols: [CGColor], _ from: CGPoint, _ to: CGPoint) {
    ctx.saveGState(); ctx.addPath(path); ctx.clip()
    let g = CGGradient(colorsSpace: cs, colors: cols as CFArray, locations: nil)!
    ctx.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.restoreGState()
}
// Hintergrund (Apple-Raster: 824 px Körper, Radius ~185)
let bg = rr(CGRect(x: 100, y: 100, width: 824, height: 824), 185)
grad(bg, [c(44,44,48), c(8,8,10)], CGPoint(x: 0, y: 924), CGPoint(x: 0, y: 100))
ctx.saveGState(); ctx.addPath(bg); ctx.setStrokeColor(c(255,255,255,0.10)); ctx.setLineWidth(3); ctx.strokePath(); ctx.restoreGState()

// Fuß
let neck = CGMutablePath()
neck.move(to: CGPoint(x: 452, y: 330)); neck.addLine(to: CGPoint(x: 572, y: 330))
neck.addLine(to: CGPoint(x: 600, y: 236)); neck.addLine(to: CGPoint(x: 424, y: 236)); neck.closeSubpath()
grad(neck, [c(150,152,158), c(205,207,212)], CGPoint(x: 0, y: 236), CGPoint(x: 0, y: 330))
grad(rr(CGRect(x: 372, y: 216, width: 280, height: 26), 13), [c(225,227,231), c(170,172,178)], CGPoint(x: 0, y: 242), CGPoint(x: 0, y: 216))

// Gehäuse (Alu) mit Kinn
let body = CGRect(x: 196, y: 318, width: 632, height: 476)
ctx.saveGState(); ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 40, color: c(0,0,0,0.55))
ctx.addPath(rr(body, 40)); ctx.setFillColor(c(200,202,207)); ctx.fillPath(); ctx.restoreGState()
grad(rr(body, 40), [c(236,238,241), c(196,199,204)], CGPoint(x: 0, y: 794), CGPoint(x: 0, y: 318))
// Bildschirm: schwarzer Rand + blaues Display
let bezel = CGRect(x: 214, y: 408, width: 596, height: 368)
ctx.addPath(rr(bezel, 24)); ctx.setFillColor(c(16,16,18)); ctx.fillPath()
let screen = bezel.insetBy(dx: 16, dy: 16)
grad(rr(screen, 12), [c(40,150,255), c(0,113,227), c(0,64,160)], CGPoint(x: screen.minX, y: screen.maxY), CGPoint(x: screen.maxX, y: screen.minY))

// Funkwellen (weiß) auf dem Display
let cx = screen.midX, cy = screen.minY + 62
ctx.setStrokeColor(c(255,255,255)); ctx.setLineCap(.round); ctx.setLineWidth(30)
for rad in [CGFloat(88), 150, 212] {
    ctx.addArc(center: CGPoint(x: cx, y: cy), radius: rad, startAngle: .pi * 0.25, endAngle: .pi * 0.75, clockwise: false)
    ctx.strokePath()
}
ctx.setFillColor(c(255,255,255)); ctx.fillEllipse(in: CGRect(x: cx - 24, y: cy - 24, width: 48, height: 48))

let img = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: img)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
