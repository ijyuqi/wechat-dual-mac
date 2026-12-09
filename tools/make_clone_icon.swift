import AppKit

// Draws the project's own dual-instance icon from scratch. It deliberately does
// not read WeChat's AppIcon.icns; the only inputs are colors, shapes and text.
//
// Usage: make_clone_icon <out.png>

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: make_clone_icon <out.png>\n".utf8))
    exit(1)
}
let outURL = URL(fileURLWithPath: CommandLine.arguments[1])
let side = 1024

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: side,
    pixelsHigh: side,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
), let context = NSGraphicsContext(bitmapImageRep: rep) else {
    FileHandle.standardError.write(Data("cannot create bitmap\n".utf8))
    exit(1)
}

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(calibratedRed: r, green: g, blue: b, alpha: a)
}

func shadow(_ dy: CGFloat, _ blur: CGFloat, _ alpha: CGFloat) {
    let s = NSShadow()
    s.shadowColor = NSColor.black.withAlphaComponent(alpha)
    s.shadowBlurRadius = blur
    s.shadowOffset = NSSize(width: 0, height: -dy)
    s.set()
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context
context.shouldAntialias = true

// Rounded-square background: deep navy to teal-green.
let backgroundRect = NSRect(x: 24, y: 24, width: 976, height: 976)
let background = NSBezierPath(roundedRect: backgroundRect, xRadius: 218, yRadius: 218)
background.addClip()
NSGradient(colors: [color(0.035, 0.11, 0.16), color(0.03, 0.31, 0.27)])?
    .draw(in: backgroundRect, angle: -52)

// Soft glows.
color(0.12, 0.75, 0.58, 0.24).setFill()
NSBezierPath(ovalIn: NSRect(x: -170, y: 430, width: 760, height: 760)).fill()
color(1, 1, 1, 0.05).setFill()
NSBezierPath(ovalIn: NSRect(x: 520, y: -220, width: 680, height: 680)).fill()

// Back window: cream, with message lines.
let backRect = NSRect(x: 154, y: 382, width: 500, height: 400)
shadow(16, 36, 0.30)
let backWindow = NSBezierPath(roundedRect: backRect, xRadius: 66, yRadius: 66)
color(0.94, 0.98, 0.95).setFill()
backWindow.fill()
NSShadow().set()

for (index, width) in [300.0, 340.0, 220.0].enumerated() {
    let bar = NSRect(
        x: backRect.minX + 68,
        y: backRect.maxY - 118 - CGFloat(index) * 82,
        width: width,
        height: 30
    )
    color(0.12, 0.44, 0.37, index == 0 ? 0.50 : 0.28).setFill()
    NSBezierPath(roundedRect: bar, xRadius: 15, yRadius: 15).fill()
}

// A small dot cluster in the back window.
for index in 0..<3 {
    color(0.12, 0.46, 0.39, 0.45).setFill()
    NSBezierPath(ovalIn: NSRect(x: backRect.maxX - 128 + CGFloat(index) * 30,
                                y: backRect.minY + 54,
                                width: 16, height: 16)).fill()
}

// Front window: bright green, with a white chat bubble.
let frontRect = NSRect(x: 390, y: 190, width: 520, height: 420)
shadow(20, 40, 0.35)
let frontWindow = NSBezierPath(roundedRect: frontRect, xRadius: 66, yRadius: 66)
NSGradient(colors: [color(0.20, 0.88, 0.58), color(0.04, 0.62, 0.50)])?
    .draw(in: frontWindow, angle: -50)
NSShadow().set()
color(1, 1, 1, 0.90).setStroke()
frontWindow.lineWidth = 9
frontWindow.stroke()

// White speech bubble inside the front window.
let bubbleRect = NSRect(x: frontRect.minX + 66, y: frontRect.minY + 108, width: 318, height: 184)
let bubble = NSBezierPath(roundedRect: bubbleRect, xRadius: 92, yRadius: 92)
color(1, 1, 1, 0.98).setFill()
bubble.fill()

let tail = NSBezierPath()
tail.move(to: NSPoint(x: bubbleRect.minX + 78, y: bubbleRect.minY + 28))
tail.line(to: NSPoint(x: bubbleRect.minX + 38, y: bubbleRect.minY - 34))
tail.line(to: NSPoint(x: bubbleRect.minX + 156, y: bubbleRect.minY + 28))
tail.close()
color(1, 1, 1, 0.98).setFill()
tail.fill()

for index in 0..<3 {
    color(0.04, 0.55, 0.43).setFill()
    NSBezierPath(ovalIn: NSRect(x: bubbleRect.minX + 86 + CGFloat(index) * 74,
                                y: bubbleRect.midY - 15,
                                width: 30, height: 30)).fill()
}

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write(Data("cannot encode png\n".utf8))
    exit(1)
}
try png.write(to: outURL)
print("wrote \(outURL.path)")
