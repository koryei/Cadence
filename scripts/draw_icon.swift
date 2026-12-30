// Draws the app icon in every size macOS asks for.
// Usage: swift scripts/draw_icon.swift OUTPUT.iconset

import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func draw(pixels: Int) -> Data {
    let image = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    // Measurements follow Apple's icon grid of 1024 points.
    let scale = NSAffineTransform()
    scale.scale(by: CGFloat(pixels) / 1024)
    scale.concat()

    let tile = NSBezierPath(
        roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    let top = NSColor(srgbRed: 0.24, green: 0.27, blue: 0.36, alpha: 1)
    let bottom = NSColor(srgbRed: 0.10, green: 0.11, blue: 0.16, alpha: 1)
    NSGradient(starting: top, ending: bottom)!.draw(in: tile, angle: -90)

    // A short phrase: rising, falling and coming to rest.
    NSColor.white.setFill()
    let heights: [CGFloat] = [120, 260, 440, 300, 180, 64]
    let (width, gap): (CGFloat, CGFloat) = (56, 44)
    let total = CGFloat(heights.count) * (width + gap) - gap
    for (index, height) in heights.enumerated() {
        let bar = NSRect(
            x: 512 - total / 2 + CGFloat(index) * (width + gap), y: 512 - height / 2, width: width,
            height: height)
        NSBezierPath(roundedRect: bar, xRadius: width / 2, yRadius: width / 2).fill()
    }
    return image.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(pixels: size).write(to: folder.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(pixels: size * 2)
        .write(to: folder.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
