import AppKit
import Foundation

// Original, code-drawn artwork: a shield with two tunnel openings.
// No SF Symbol artwork is embedded in the app icon.
func drawIcon(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.cgContext.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    context.cgContext.setAllowsAntialiasing(true)

    let base = NSBezierPath(roundedRect: NSRect(x: 80, y: 80, width: 864, height: 864), xRadius: 190, yRadius: 190)
    NSGradient(starting: NSColor(srgbRed: 0.13, green: 0.32, blue: 0.68, alpha: 1),
        ending: NSColor(srgbRed: 0.30, green: 0.53, blue: 0.88, alpha: 1))!.draw(in: base, angle: 90)

    let shield = NSBezierPath()
    shield.move(to: NSPoint(x: 512, y: 238))
    shield.curve(to: NSPoint(x: 276, y: 590), controlPoint1: NSPoint(x: 355, y: 327), controlPoint2: NSPoint(x: 276, y: 445))
    shield.line(to: NSPoint(x: 276, y: 722))
    shield.curve(to: NSPoint(x: 512, y: 806), controlPoint1: NSPoint(x: 355, y: 739), controlPoint2: NSPoint(x: 432, y: 765))
    shield.curve(to: NSPoint(x: 748, y: 722), controlPoint1: NSPoint(x: 592, y: 765), controlPoint2: NSPoint(x: 669, y: 739))
    shield.line(to: NSPoint(x: 748, y: 590))
    shield.curve(to: NSPoint(x: 512, y: 238), controlPoint1: NSPoint(x: 748, y: 445), controlPoint2: NSPoint(x: 669, y: 327))
    shield.close()
    NSColor(srgbRed: 0.94, green: 0.97, blue: 1, alpha: 1).setFill()
    shield.fill()

    // Two simple arches stay recognizable at small Finder/Spotlight sizes.
    for x: CGFloat in [364, 536] {
        let opening = NSBezierPath()
        opening.move(to: NSPoint(x: x, y: 430))
        opening.line(to: NSPoint(x: x, y: 610))
        opening.curve(to: NSPoint(x: x + 62, y: 672), controlPoint1: NSPoint(x: x, y: 644), controlPoint2: NSPoint(x: x + 28, y: 672))
        opening.curve(to: NSPoint(x: x + 124, y: 610), controlPoint1: NSPoint(x: x + 96, y: 672), controlPoint2: NSPoint(x: x + 124, y: 644))
        opening.line(to: NSPoint(x: x + 124, y: 430))
        opening.close()
        NSColor(srgbRed: 0.18, green: 0.39, blue: 0.75, alpha: 1).setFill()
        opening.fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let iconset = folder.appendingPathComponent("AppIcon.iconset", isDirectory: true)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try drawIcon(points * scale).write(to: iconset.appendingPathComponent(name))
    }
}
try drawIcon(1024).write(to: folder.appendingPathComponent("AppIcon.png"))
let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["--convert", "icns", iconset.path, "--output", folder.appendingPathComponent("AppIcon.icns").path]
try process.run()
process.waitUntilExit()
guard process.terminationStatus == 0 else { fatalError("iconutil failed") }
try FileManager.default.removeItem(at: iconset)
