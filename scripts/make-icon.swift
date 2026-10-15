// Renders the app icon: a railway switch on a blue rounded square.
// Usage: swift scripts/make-icon.swift <output.iconset>
import AppKit

let output = URL(filePath: CommandLine.arguments[1], directoryHint: .isDirectory)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

func render(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    // Draw on a 1024 canvas, following the macOS icon grid (824pt body, 100pt margin).
    ctx.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)

    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    ctx.addPath(shape)
    ctx.setFillColor(NSColor.black.cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()
    let gradient = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [
            NSColor(red: 0.20, green: 0.56, blue: 0.98, alpha: 1).cgColor,
            NSColor(red: 0.08, green: 0.24, blue: 0.62, alpha: 1).cgColor,
        ] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.setLineWidth(64)

    // The diverging track, highlighted: this is where links get switched.
    let branch = CGMutablePath()
    branch.move(to: CGPoint(x: 400, y: 470))
    branch.addCurve(to: CGPoint(x: 624, y: 770), control1: CGPoint(x: 400, y: 610), control2: CGPoint(x: 624, y: 620))
    ctx.addPath(branch)
    ctx.setStrokeColor(NSColor(red: 1.0, green: 0.76, blue: 0.24, alpha: 1).cgColor)
    ctx.strokePath()

    // The straight track.
    ctx.move(to: CGPoint(x: 400, y: 230))
    ctx.addLine(to: CGPoint(x: 400, y: 790))
    ctx.setStrokeColor(NSColor.white.cgColor)
    ctx.strokePath()

    // End points.
    func dot(_ point: CGPoint, _ color: NSColor) {
        ctx.setFillColor(color.cgColor)
        ctx.fillEllipse(in: CGRect(x: point.x - 58, y: point.y - 58, width: 116, height: 116))
    }
    dot(CGPoint(x: 400, y: 230), .white)
    dot(CGPoint(x: 400, y: 790), .white)
    dot(CGPoint(x: 624, y: 770), NSColor(red: 1.0, green: 0.76, blue: 0.24, alpha: 1))
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for points in [16, 32, 128, 256, 512] {
    try render(pixels: points).write(to: output.appending(path: "icon_\(points)x\(points).png"))
    try render(pixels: points * 2).write(to: output.appending(path: "icon_\(points)x\(points)@2x.png"))
}
