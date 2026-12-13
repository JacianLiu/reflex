// Render the optional Finder background at the output path supplied by make-dmg.sh.
import AppKit

func render(scale: Int, instruction: String) -> Data {
    let w = 640 * scale, h = 400 * scale, s = CGFloat(scale)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let full = NSRect(x: 0, y: 0, width: w, height: h)
    NSGradient(colors: [NSColor(red: 0.98, green: 0.95, blue: 1.0, alpha: 1),
                        NSColor(red: 1.0, green: 0.93, blue: 0.95, alpha: 1)])!.draw(in: full, angle: -30)

    // arrow between the app (x=170) and Applications (x=470), icon centre y=200 from top
    let y = CGFloat(h) - 200 * s
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 265 * s, y: y))
    arrow.line(to: NSPoint(x: 375 * s, y: y))
    arrow.move(to: NSPoint(x: 355 * s, y: y + 16 * s))
    arrow.line(to: NSPoint(x: 377 * s, y: y))
    arrow.line(to: NSPoint(x: 355 * s, y: y - 16 * s))
    arrow.lineWidth = 6 * s
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    NSColor(red: 0.6, green: 0.4, blue: 0.9, alpha: 0.55).setStroke()
    arrow.stroke()

    let para = NSMutableParagraphStyle(); para.alignment = .center
    let text = NSAttributedString(string: instruction, attributes: [
        .font: NSFont.systemFont(ofSize: 15 * s, weight: .medium),
        .foregroundColor: NSColor(white: 0.35, alpha: 1), .paragraphStyle: para])
    text.draw(in: NSRect(x: 0, y: 70 * s, width: CGFloat(w), height: 24 * s))
    NSGraphicsContext.restoreGraphicsState()
    return rep.tiffRepresentation!
}
let arguments = CommandLine.arguments
let language = arguments.count == 3 ? arguments[2] : "zh-Hans"
guard (2...3).contains(arguments.count), ["zh-Hans", "en"].contains(language) else {
    fputs("Usage: swift scripts/dmg-background.swift /path/to/background.tiff [zh-Hans|en]\n", stderr)
    exit(2)
}
let instruction = language == "en" ? "Drag Reflex to Applications" : "将 Reflex 拖到「应用程序」"
try render(scale: 1, instruction: instruction).write(to: URL(fileURLWithPath: arguments[1]), options: .atomic)
