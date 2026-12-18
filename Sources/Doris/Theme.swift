import AppKit
import SwiftUI

/// Doris's colours, from the theme picked in the Themes window (see Themes.swift for the palettes).
/// Views use these names, never system colours, so every theme reaches every corner of the app.
enum Theme {
    private static var p: Palette { ThemeManager.shared.palette }

    // Layers, darkest first (lightest first in a light theme).
    static var sidebar: Color { hex(p.sidebar) }
    static var chrome: Color { hex(p.chrome) }      // header, icon strip, note bar
    static var list: Color { hex(p.list) }
    static var editor: Color { hex(p.editor) }
    static var raised: Color { hex(p.raised) }      // cards, fields, chips
    static var raisedHover: Color { hex(p.raisedHover) }
    static var hairline: Color { p.isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.09) }

    /// The highlight colour: selection, caret, checkboxes, icons.
    static var accent: Color { hex(p.accent) }
    /// Notes' colour, so they stand apart from to-dos.
    static var note: Color { hex(p.note) }
    static var selection: Color { accent.opacity(p.isDark ? 0.16 : 0.13) }

    // The theme's signature gradient.
    static var gradientColors: [Color] { p.stops.map { hex($0) } }
    static var gradient: LinearGradient { LinearGradient(colors: gradientColors, startPoint: .leading, endPoint: .trailing) }
    static var gradientDown: LinearGradient { LinearGradient(colors: gradientColors, startPoint: .top, endPoint: .bottom) }
    static var gradientDiagonal: LinearGradient {
        LinearGradient(colors: gradientColors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    // AppKit versions, for the window and the note editor.
    static var nsChrome: NSColor { nsHex(p.chrome) }
    static var nsAccent: NSColor { nsHex(p.accent) }

    static func hex(_ value: Int, _ alpha: Double = 1) -> Color {
        Color(nsColor: nsHex(value, alpha))
    }

    static func nsHex(_ value: Int, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255, alpha: alpha)
    }

    /// The rounded system font, for headings in the note editor.
    static func roundedFont(size: CGFloat, weight: NSFont.Weight) -> NSFont {
        let font = NSFont.systemFont(ofSize: size, weight: weight)
        guard let descriptor = font.fontDescriptor.withDesign(.rounded) else { return font }
        return NSFont(descriptor: descriptor, size: size) ?? font
    }
}

/// A rounded-square checkbox that fills with the theme's gradient when done.
struct AccentCheckbox: View {
    let done: Bool
    var size: CGFloat = 16

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.3)
                .strokeBorder(done ? Color.clear : Color.secondary.opacity(0.7), lineWidth: 1.5)
                .background(
                    RoundedRectangle(cornerRadius: size * 0.3)
                        .fill(done ? AnyShapeStyle(Theme.gradientDiagonal) : AnyShapeStyle(Color.clear))
                )
            if done {
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.6, weight: .heavy))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .shadow(color: done ? Theme.accent.opacity(0.4) : .clear, radius: 3, y: 1)
        .animation(.easeOut(duration: 0.15), value: done)
    }
}

/// A text field in a raised, rounded box that glows in the theme's colours while focused.
struct ThemedFieldBackground: ViewModifier {
    var focused: Bool
    var cornerRadius: CGFloat = 8

    func body(content: Content) -> some View {
        content
            .background(Theme.raised, in: RoundedRectangle(cornerRadius: cornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(focused ? AnyShapeStyle(Theme.gradient) : AnyShapeStyle(Theme.hairline),
                                  lineWidth: focused ? 1.5 : 1)
            )
            .shadow(color: focused ? Theme.accent.opacity(0.25) : .clear, radius: 6)
            .animation(.easeOut(duration: 0.15), value: focused)
    }
}

/// Small uppercase heading with wide letter spacing, used for list and sidebar sections.
struct SectionLabel: View {
    let title: String
    var symbol: String? = nil
    var color: Color? = nil

    var body: some View {
        HStack(spacing: 5) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(color ?? .secondary)
            }
            Text(title.uppercased())
                .font(.system(size: 10, weight: .bold))
                .tracking(1.1)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}
