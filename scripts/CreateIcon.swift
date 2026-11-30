import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
func draw(_ size: Int, name: String) throws {
    let representation = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: representation)
    NSColor.clear.setFill()
    NSRect(x: 0, y: 0, width: size, height: size).fill(using: .copy)
    let scale = CGFloat(size) / 1024
    let transform = NSAffineTransform(); transform.scale(by: scale); transform.concat()
    NSColor(calibratedRed: 0.08, green: 0.12, blue: 0.17, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 34, y: 34, width: 956, height: 956), xRadius: 216, yRadius: 216).fill()
    NSColor(calibratedRed: 0.18, green: 0.26, blue: 0.29, alpha: 1).setStroke()
    let ring = NSBezierPath(ovalIn: NSRect(x: 244, y: 300, width: 536, height: 536)); ring.lineWidth = 64; ring.stroke()
    NSColor(calibratedRed: 0.29, green: 0.86, blue: 0.63, alpha: 1).setStroke()
    let arc = NSBezierPath(); arc.appendArc(withCenter: NSPoint(x: 512, y: 568), radius: 268, startAngle: 90, endAngle: 350, clockwise: true); arc.lineWidth = 64; arc.lineCapStyle = .round; arc.stroke()
    NSColor(calibratedRed: 0.88, green: 0.95, blue: 0.92, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 224, y: 205, width: 576, height: 145), xRadius: 48, yRadius: 48).fill()
    NSColor(calibratedRed: 0.15, green: 0.48, blue: 0.35, alpha: 1).setFill()
    NSBezierPath(ovalIn: NSRect(x: 685, y: 255, width: 42, height: 42)).fill()
    NSColor(calibratedRed: 0.29, green: 0.86, blue: 0.63, alpha: 1).setStroke()
    let tick = NSBezierPath(); tick.move(to: NSPoint(x: 414, y: 570)); tick.line(to: NSPoint(x: 488, y: 500)); tick.line(to: NSPoint(x: 628, y: 650)); tick.lineWidth = 50; tick.lineCapStyle = .round; tick.lineJoinStyle = .round; tick.stroke()
    NSGraphicsContext.restoreGraphicsState()
    try representation.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(name))
}
for size in [16, 32, 128, 256, 512] {
    try draw(size, name: "icon_\(size)x\(size).png")
    try draw(size * 2, name: "icon_\(size)x\(size)@2x.png")
}
