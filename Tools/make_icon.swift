// Draws the app icon (a falling line over a dashed benchmark, in the dashboard's
// colours) and writes Resources/AppIcon.icns. Run: swift Tools/make_icon.swift <out-dir>
import AppKit

let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources"
func hex(_ v: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
            blue: CGFloat(v & 0xFF) / 255, alpha: a)
}

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: 1024, height: 1024)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    // Body: macOS icon grid, 824 pt square with ~185 pt corners, soft drop shadow.
    let body = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
    shadow.shadowOffset = NSSize(width: 0, height: -10)
    shadow.shadowBlurRadius = 24
    shadow.set()
    hex(0x152130).setFill()
    body.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: hex(0x26384F), ending: hex(0x111A25))!.draw(in: body, angle: -90)

    NSGraphicsContext.saveGraphicsState()
    body.addClip()

    // Grid
    hex(0xFFFFFF, 0.07).setStroke()
    for y in [300.0, 440.0, 580.0, 720.0] {
        let g = NSBezierPath(); g.move(to: NSPoint(x: 190, y: y)); g.line(to: NSPoint(x: 834, y: y))
        g.lineWidth = 5; g.stroke()
    }

    // Benchmark: dashed line
    let bench = NSBezierPath()
    bench.move(to: NSPoint(x: 190, y: 580)); bench.line(to: NSPoint(x: 834, y: 580))
    bench.lineWidth = 16; bench.lineCapStyle = .round
    bench.setLineDash([1, 46], count: 2, phase: 0)
    hex(0x8C99FF, 0.9).setStroke()
    bench.stroke()

    // Falling line with a fill under it
    let pts = [NSPoint(x: 200, y: 720), NSPoint(x: 330, y: 650), NSPoint(x: 445, y: 700),
               NSPoint(x: 565, y: 520), NSPoint(x: 680, y: 560), NSPoint(x: 800, y: 330)]
    let area = NSBezierPath(); area.move(to: NSPoint(x: pts[0].x, y: 100))
    pts.forEach { area.line(to: $0) }
    area.line(to: NSPoint(x: pts.last!.x, y: 100)); area.close()
    NSGradient(starting: hex(0xFF7B6B, 0.38), ending: hex(0xFF7B6B, 0))!.draw(in: area, angle: -90)

    let line = NSBezierPath(); line.move(to: pts[0]); pts.dropFirst().forEach { line.line(to: $0) }
    line.lineWidth = 44; line.lineJoinStyle = .round; line.lineCapStyle = .round
    hex(0xFF7B6B).setStroke(); line.stroke()

    let end = pts.last!
    let ring = NSBezierPath(ovalIn: NSRect(x: end.x - 52, y: end.y - 52, width: 104, height: 104))
    hex(0x152130).setFill(); ring.fill()
    let dot = NSBezierPath(ovalIn: NSRect(x: end.x - 36, y: end.y - 36, width: 72, height: 72))
    hex(0xFF7B6B).setFill(); dot.fill()

    NSGraphicsContext.restoreGraphicsState()
    // Hairline edge highlight
    hex(0xFFFFFF, 0.10).setStroke(); body.lineWidth = 3; body.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let fm = FileManager.default
let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon-\(getpid()).iconset")
try? fm.removeItem(at: iconset)
try! fm.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try! render(base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try! render(base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
try! fm.createDirectory(atPath: outDir, withIntermediateDirectories: true)
try! render(1024).write(to: URL(fileURLWithPath: outDir).appendingPathComponent("AppIcon-1024.png"))
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", URL(fileURLWithPath: outDir).appendingPathComponent("AppIcon.icns").path]
try! p.run(); p.waitUntilExit()
try? fm.removeItem(at: iconset)
print(p.terminationStatus == 0 ? "wrote \(outDir)/AppIcon.icns" : "iconutil failed")
