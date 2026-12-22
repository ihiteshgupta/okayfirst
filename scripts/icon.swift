// Turns assets/icon.svg into the app icon sizes: swift scripts/icon.swift assets/icon.svg out.iconset
import Cocoa
let art = NSImage(contentsOfFile: CommandLine.arguments[1])!, out = CommandLine.arguments[2]
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
for (pt, x) in [16, 32, 128, 256, 512].flatMap({ [($0, 1), ($0, 2)] }) {
    let n = pt * x
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r); NSGraphicsContext.current!.imageInterpolation = .high
    art.draw(in: NSRect(x: 0, y: 0, width: n, height: n))
    NSGraphicsContext.restoreGraphicsState()
    try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/icon_\(pt)x\(pt)\(x == 2 ? "@2x" : "").png"))
}
