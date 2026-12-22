// Draws the app icon: swift icon.swift <output.iconset>
import AppKit

let folder = URL(filePath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = points * scale, s = CGFloat(px)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let tile = NSBezierPath(roundedRect: NSRect(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8), xRadius: s * 0.18, yRadius: s * 0.18)
        NSGradient(starting: NSColor(red: 0.16, green: 0.20, blue: 0.18, alpha: 1), ending: NSColor(red: 0.06, green: 0.08, blue: 0.07, alpha: 1))!.draw(in: tile, angle: -90)
        NSColor(red: 0.30, green: 0.78, blue: 0.60, alpha: 1).setStroke()
        let mark = NSBezierPath()
        mark.lineWidth = s * 0.07; mark.lineCapStyle = .round; mark.lineJoinStyle = .round
        mark.move(to: NSPoint(x: s * 0.5, y: s * 0.72)); mark.line(to: NSPoint(x: s * 0.5, y: s * 0.42))
        mark.move(to: NSPoint(x: s * 0.37, y: s * 0.54)); mark.line(to: NSPoint(x: s * 0.5, y: s * 0.41)); mark.line(to: NSPoint(x: s * 0.63, y: s * 0.54))
        mark.move(to: NSPoint(x: s * 0.33, y: s * 0.29)); mark.line(to: NSPoint(x: s * 0.67, y: s * 0.29))
        mark.stroke()
        try rep.representation(using: .png, properties: [:])!.write(to: folder.appending(path: "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
    }
}
