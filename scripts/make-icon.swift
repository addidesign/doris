// Draws Doris's 1024×1024 app icon: a "D" with a checkmark inside, on a warm gradient.
// Build and run: swiftc scripts/make-icon.swift -o build/make-icon && build/make-icon Resources/AppIcon.png
import AppKit

let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.png"
let size: CGFloat = 1024

guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { exit(1) }

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

func rgb(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

// Rounded square with a soft drop shadow, inset like standard macOS icons.
let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = NSBezierPath(roundedRect: tile, xRadius: 186, yRadius: 186)

NSGraphicsContext.saveGraphicsState()
let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
shadow.shadowBlurRadius = 24
shadow.shadowOffset = NSSize(width: 0, height: -10)
shadow.set()
rgb(0xF2547D).setFill()
tilePath.fill()
NSGraphicsContext.restoreGraphicsState()

NSGradient(colors: [rgb(0xFFA25C), rgb(0xFF6F61), rgb(0xE8457A)],
           atLocations: [0, 0.5, 1], colorSpace: .sRGB)!
    .draw(in: tilePath, angle: -90)

// Gentle highlight across the top half.
NSGraphicsContext.saveGraphicsState()
tilePath.addClip()
NSGradient(starting: NSColor.white.withAlphaComponent(0.18), ending: NSColor.white.withAlphaComponent(0))!
    .draw(in: NSRect(x: tile.minX, y: tile.midY, width: tile.width, height: tile.height / 2), angle: -90)
NSGraphicsContext.restoreGraphicsState()

// The "D": a straight back and a half-circle bowl, drawn as a thick rounded outline.
let left: CGFloat = 300, bottom: CGFloat = 262, top: CGFloat = 762
let radius = (top - bottom) / 2
let bowlCenter = NSPoint(x: 744 - radius, y: (top + bottom) / 2)
let letter = NSBezierPath()
letter.move(to: NSPoint(x: left, y: bottom))
letter.line(to: NSPoint(x: left, y: top))
letter.line(to: NSPoint(x: bowlCenter.x, y: top))
letter.appendArc(withCenter: bowlCenter, radius: radius, startAngle: 90, endAngle: -90, clockwise: true)
letter.close()
letter.lineWidth = 74
letter.lineJoinStyle = .round
letter.lineCapStyle = .round

// The checkmark inside the D.
let check = NSBezierPath()
check.move(to: NSPoint(x: 405, y: 518))
check.line(to: NSPoint(x: 482, y: 438))
check.line(to: NSPoint(x: 628, y: 604))
check.lineWidth = 66
check.lineJoinStyle = .round
check.lineCapStyle = .round

NSGraphicsContext.saveGraphicsState()
let markShadow = NSShadow()
markShadow.shadowColor = rgb(0x8A1F3D, 0.35)
markShadow.shadowBlurRadius = 14
markShadow.shadowOffset = NSSize(width: 0, height: -6)
markShadow.set()
NSColor.white.setStroke()
letter.stroke()
check.stroke()
NSGraphicsContext.restoreGraphicsState()

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
try png.write(to: URL(fileURLWithPath: output))
