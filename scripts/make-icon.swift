// Build the macOS icon and documentation preview from the approved artwork.
// Run from the repository root: swift scripts/make-icon.swift
import AppKit

func render(_ art: NSImage, size: Int) throws -> Data {
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ), let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
        throw CocoaError(.fileWriteUnknown)
    }
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    let rect = NSRect(x: 0, y: 0, width: size, height: size)
    art.draw(in: rect, from: .zero, operation: .copy, fraction: 1)

    guard let png = bitmap.representation(using: .png, properties: [:]) else {
        throw CocoaError(.fileWriteUnknown)
    }
    return png
}

func writeAssets() throws {
    let source = URL(fileURLWithPath: "Resources/icon-art.png")
    guard let art = NSImage(contentsOf: source), art.size.width > 0, art.size.width == art.size.height else {
        throw CocoaError(.fileReadCorruptFile, userInfo: [NSURLErrorKey: source])
    }
    let manager = FileManager.default
    let work = manager.temporaryDirectory.appendingPathComponent("reflex-icon-\(UUID().uuidString)")
    let iconset = work.appendingPathComponent("AppIcon.iconset")
    try manager.createDirectory(at: iconset, withIntermediateDirectories: true)
    defer { try? manager.removeItem(at: work) }

    for size in [16, 32, 128, 256, 512] {
        let name = "icon_\(size)x\(size)"
        try render(art, size: size).write(to: iconset.appendingPathComponent("\(name).png"))
        try render(art, size: size * 2).write(to: iconset.appendingPathComponent("\(name)@2x.png"))
    }

    let output = work.appendingPathComponent("AppIcon.icns")
    let iconutil = Process()
    iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    iconutil.arguments = ["-c", "icns", iconset.path, "-o", output.path]
    try iconutil.run()
    iconutil.waitUntilExit()
    guard iconutil.terminationStatus == 0 else {
        throw CocoaError(.fileWriteUnknown)
    }

    try Data(contentsOf: output).write(to: URL(fileURLWithPath: "Resources/AppIcon.icns"), options: .atomic)
    try render(art, size: 512).write(to: URL(fileURLWithPath: "docs/icon.png"), options: .atomic)
}

try writeAssets()
