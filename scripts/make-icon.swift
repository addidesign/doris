// Draws Doris's 1024×1024 app icon in the Arctic Night theme: a dark navy tile with the "D" and its
// checkmark drawn in the theme's icy gradient (pale blue → blue → lavender), with a soft glow.
// Build and run: swiftc scripts/make-icon.swift -o build/make-icon && build/make-icon Resources/AppIcon.png
import AppKit

let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.png"
let size: CGFloat = 1024

guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { exit(1) }

NSGraphicsContext.saveGraphicsState()
let graphics = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = graphics
let ctx = graphics.cgContext

func rgb(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func gradient(_ colors: [CGColor], _ locations: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: locations)!
}

// Arctic Night's icy gradient, top-left to bottom-right.
let ice = gradient([rgb(0xE0F2FE), rgb(0x93C5FD), rgb(0x818CF8)], [0, 0.5, 1])

// Rounded square with a soft drop shadow, inset like standard macOS icons.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: rgb(0x000000, 0.35))
ctx.addPath(tilePath)
ctx.setFillColor(rgb(0x0F141A))
ctx.fillPath()
ctx.restoreGState()

// The tile: deep navy, a little lighter at the top, with a faint icy glow behind the letter.
ctx.saveGState()
ctx.addPath(tilePath)
ctx.clip()
ctx.drawLinearGradient(gradient([rgb(0x1C2533), rgb(0x0C1016)], [0, 1]),
                       start: CGPoint(x: 512, y: tile.maxY), end: CGPoint(x: 512, y: tile.minY), options: [])
ctx.drawRadialGradient(gradient([rgb(0x93C5FD, 0.22), rgb(0x818CF8, 0)], [0, 1]),
                       startCenter: CGPoint(x: 512, y: 540), startRadius: 0,
                       endCenter: CGPoint(x: 512, y: 540), endRadius: 430, options: [])
ctx.restoreGState()

// A hairline rim so the dark tile holds its shape on a dark Dock.
ctx.saveGState()
ctx.addPath(CGPath(roundedRect: tile.insetBy(dx: 2, dy: 2), cornerWidth: 184, cornerHeight: 184, transform: nil))
ctx.setStrokeColor(rgb(0xFFFFFF, 0.10))
ctx.setLineWidth(4)
ctx.strokePath()
ctx.restoreGState()

// The "D": a straight back and a half-circle bowl, as a thick rounded outline.
let left: CGFloat = 300, bottom: CGFloat = 262, top: CGFloat = 762
let radius = (top - bottom) / 2
let bowlCenter = CGPoint(x: 744 - radius, y: (top + bottom) / 2)
let letter = CGMutablePath()
letter.move(to: CGPoint(x: left, y: bottom))
letter.addLine(to: CGPoint(x: left, y: top))
letter.addLine(to: CGPoint(x: bowlCenter.x, y: top))
letter.addArc(center: bowlCenter, radius: radius, startAngle: .pi / 2, endAngle: -.pi / 2, clockwise: true)
letter.closeSubpath()
let letterOutline = letter.copy(strokingWithWidth: 74, lineCap: .round, lineJoin: .round, miterLimit: 10)

// The checkmark inside the D.
let check = CGMutablePath()
check.move(to: CGPoint(x: 405, y: 518))
check.addLine(to: CGPoint(x: 482, y: 438))
check.addLine(to: CGPoint(x: 628, y: 604))
let checkOutline = check.copy(strokingWithWidth: 66, lineCap: .round, lineJoin: .round, miterLimit: 10)

let mark = CGMutablePath()
mark.addPath(letterOutline)
mark.addPath(checkOutline)

// Glow under the mark.
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 40, color: rgb(0x93C5FD, 0.55))
ctx.addPath(mark)
ctx.setFillColor(rgb(0x93C5FD))
ctx.fillPath()
ctx.restoreGState()

// The mark itself, filled with the icy gradient.
ctx.saveGState()
ctx.addPath(mark)
ctx.clip()
ctx.drawLinearGradient(ice, start: CGPoint(x: 260, y: 790), end: CGPoint(x: 780, y: 230), options: [])
ctx.restoreGState()

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
do {
    try png.write(to: URL(fileURLWithPath: output))
} catch {
    print("Could not write \(output): \(error)")
    exit(1)
}
