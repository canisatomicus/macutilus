// Renders Resources/AppIcon.icns: an Adwaita-blue folder on a light squircle.
import AppKit

func render(_ size: CGFloat) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let inset = size * 0.1
    let tile = NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let shadow = NSShadow()
    shadow.shadowBlurRadius = size * 0.02
    shadow.shadowOffset = NSSize(width: 0, height: -size * 0.01)
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
    shadow.set()
    let squircle = NSBezierPath(roundedRect: tile, xRadius: tile.width * 0.225, yRadius: tile.width * 0.225)
    NSGradient(starting: NSColor(white: 0.99, alpha: 1), ending: NSColor(white: 0.88, alpha: 1))!
        .draw(in: squircle, angle: -90)
    NSShadow().set()

    let config = NSImage.SymbolConfiguration(pointSize: size * 0.5, weight: .regular)
        .applying(.init(paletteColors: [NSColor(red: 0.21, green: 0.52, blue: 0.89, alpha: 1)]))
    if let folder = NSImage(systemSymbolName: "folder.fill", accessibilityDescription: nil)?
        .withSymbolConfiguration(config) {
        let w = tile.width * 0.68
        let h = w * folder.size.height / folder.size.width
        folder.draw(in: NSRect(x: (size - w) / 2, y: (size - h) / 2 - size * 0.01, width: w, height: h))
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let iconset = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try! render(CGFloat(base * scale)).write(to: iconset.appendingPathComponent(name))
    }
}
