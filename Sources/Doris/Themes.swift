import AppKit
import Combine
import SwiftUI

// MARK: - Palettes

/// One theme. Colours are sRGB hex values.
struct Palette: Identifiable, Equatable {
    let id: String
    let name: String
    let isDark: Bool
    // Background layers: sidebar, header/bars, list, note editor, raised (cards, fields), raised on hover.
    let sidebar: Int
    let chrome: Int
    let list: Int
    let editor: Int
    let raised: Int
    let raisedHover: Int
    /// The signature gradient, three stops.
    let stops: [Int]
    let accent: Int
    let note: Int

    /// A dark theme whose layers step up gently from `base`.
    static func dark(_ id: String, _ name: String, base: Int, stops: [Int], accent: Int? = nil, note: Int) -> Palette {
        Palette(id: id, name: name, isDark: true,
                sidebar: base,
                chrome: mix(base, 0xFFFFFF, 0.022),
                list: mix(base, 0xFFFFFF, 0.035),
                editor: mix(base, 0xFFFFFF, 0.055),
                raised: mix(base, 0xFFFFFF, 0.09),
                raisedHover: mix(base, 0xFFFFFF, 0.12),
                stops: stops, accent: accent ?? stops[1], note: note)
    }

    private static func mix(_ a: Int, _ b: Int, _ t: Double) -> Int {
        func channel(_ shift: Int) -> Int {
            let x = Double((a >> shift) & 0xFF), y = Double((b >> shift) & 0xFF)
            return Int((x + (y - x) * t).rounded()) << shift
        }
        return channel(16) | channel(8) | channel(0)
    }

    static let all: [Palette] = [
        // The original: warm near-black with the app icon's coral gradient.
        Palette(id: "ember", name: "Ember", isDark: true,
                sidebar: 0x121015, chrome: 0x16131A, list: 0x19161D, editor: 0x1D1922,
                raised: 0x252029, raisedHover: 0x2B2531,
                stops: [0xFFA25C, 0xFF6F61, 0xE8457A], accent: 0xFF6F61, note: 0xFFB46B),

        .dark("midnight-ocean", "Midnight Ocean", base: 0x0B1220, stops: [0x38BDF8, 0x3B82F6, 0x6366F1], note: 0x7DD3FC),
        .dark("aurora", "Aurora", base: 0x0B1413, stops: [0x34D399, 0x22D3EE, 0xA78BFA], accent: 0x2DD4BF, note: 0xA78BFA),
        .dark("neon-grape", "Neon Grape", base: 0x120E1A, stops: [0xC084FC, 0xA855F7, 0xEC4899], accent: 0xC084FC, note: 0xF0ABFC),
        .dark("forest", "Forest", base: 0x0E140F, stops: [0xA3E635, 0x4ADE80, 0x10B981], note: 0xFDE68A),
        .dark("espresso", "Espresso", base: 0x16110D, stops: [0xE8C39E, 0xC98B5A, 0x9A6440], accent: 0xD69C6B, note: 0xF2D3A2),
        .dark("graphite", "Graphite", base: 0x111111, stops: [0xF5F5F5, 0xBDBDBD, 0x7A7A7A], accent: 0xD4D4D4, note: 0xE5E5E5),
        .dark("cyberpunk", "Cyberpunk", base: 0x0D0B14, stops: [0xFDE047, 0xF472B6, 0x22D3EE], note: 0xFDE047),
        .dark("rosewood", "Rosewood", base: 0x170E11, stops: [0xFDA4AF, 0xF43F5E, 0xBE123C], accent: 0xFB7185, note: 0xFECDD3),
        .dark("deep-sea", "Deep Sea", base: 0x071317, stops: [0x5EEAD4, 0x14B8A6, 0x0E7490], accent: 0x2DD4BF, note: 0x99F6E4),
        .dark("sunset-boulevard", "Sunset Boulevard", base: 0x140C12, stops: [0xFBBF24, 0xF97316, 0xDB2777], note: 0xFCD34D),
        .dark("arctic-night", "Arctic Night", base: 0x0F141A, stops: [0xE0F2FE, 0x93C5FD, 0x818CF8], note: 0xC7D2FE),
        .dark("matcha", "Matcha", base: 0x10130E, stops: [0xD9F99D, 0x86EFAC, 0x65A30D], note: 0xD9F99D),
        .dark("lavender-haze", "Lavender Haze", base: 0x14111A, stops: [0xE9D5FF, 0xC4B5FD, 0x93C5FD], note: 0xF5D0FE),
        .dark("volcanic", "Volcanic", base: 0x120D0B, stops: [0xFB923C, 0xEF4444, 0x991B1B], accent: 0xF87171, note: 0xFDBA74),
        .dark("terminal", "Terminal", base: 0x0A0F0A, stops: [0x86EFAC, 0x22C55E, 0x15803D], note: 0xBBF7D0),
        .dark("amber-mono", "Amber Mono", base: 0x110E08, stops: [0xFDE68A, 0xF59E0B, 0xB45309], note: 0xFCD34D),
        .dark("synthwave", "Synthwave", base: 0x130B1F, stops: [0x22D3EE, 0xD946EF, 0xF43F5E], note: 0x67E8F9),
        .dark("slate-and-sky", "Slate & Sky", base: 0x0F172A, stops: [0x7DD3FC, 0x38BDF8, 0x0284C7], note: 0xFDE68A),
        .dark("copper", "Copper", base: 0x12100F, stops: [0xF6C69B, 0xD97745, 0x9A3412], accent: 0xE08A55, note: 0xF6C69B),
        .dark("blood-moon", "Blood Moon", base: 0x0F0A0A, stops: [0xF87171, 0xDC2626, 0x7C2D12], accent: 0xF87171, note: 0xFCA5A5),
        .dark("peacock", "Peacock", base: 0x08141A, stops: [0x2DD4BF, 0x0EA5E9, 0x7C3AED], note: 0x5EEAD4),
        .dark("mulberry", "Mulberry", base: 0x150C14, stops: [0xF9A8D4, 0xEC4899, 0x86198F], note: 0xFBCFE8),
        .dark("storm", "Storm", base: 0x111418, stops: [0xE2E8F0, 0x94A3B8, 0x64748B], accent: 0xCBD5E1, note: 0xE2E8F0),
        .dark("citrus-night", "Citrus Night", base: 0x10120C, stops: [0xFEF08A, 0xA3E635, 0x22C55E], note: 0xFEF08A),
        .dark("oxblood-and-gold", "Oxblood & Gold", base: 0x140B0D, stops: [0xFDE68A, 0xD4A017, 0x9F1239], note: 0xFDE68A),
        .dark("abyss", "Abyss", base: 0x000000, stops: [0x60A5FA, 0x818CF8, 0xC084FC], note: 0x93C5FD),

        // The one light theme.
        Palette(id: "paper", name: "Paper", isDark: false,
                sidebar: 0xF0ECE6, chrome: 0xF6F3EF, list: 0xFAF8F5, editor: 0xFFFFFF,
                raised: 0xEDE8E1, raisedHover: 0xE5DFD6,
                stops: [0xFF9A4D, 0xF2594D, 0xD63A6C], accent: 0xE5534A, note: 0xD97706),
    ]
}

extension Palette {
    /// The theme Doris starts with until another is picked.
    static let standard = all.first { $0.id == "arctic-night" } ?? all[0]
}

// MARK: - The current theme

/// Holds the chosen theme and remembers it between launches.
final class ThemeManager: ObservableObject {
    static let shared = ThemeManager()
    private static let key = "themeID"

    @Published private(set) var palette: Palette

    private init() {
        let saved = UserDefaults.standard.string(forKey: Self.key)
        palette = Palette.all.first { $0.id == saved } ?? Palette.standard
    }

    func select(_ palette: Palette) {
        guard palette != self.palette else { return }
        self.palette = palette
        UserDefaults.standard.set(palette.id, forKey: Self.key)
        applySystemAccent()
    }

    /// Gives macOS's own controls in Doris (default buttons, focus rings, menu ticks, text selection
    /// in fields) the system colour closest to the theme's accent. These are Doris's own settings;
    /// the rest of the Mac keeps its own. macOS reads them at launch, so they catch up on the next start.
    func applySystemAccent() {
        let color = Theme.nsHex(palette.accent).usingColorSpace(.sRGB) ?? .systemRed
        let defaults = UserDefaults.standard
        defaults.set(Self.systemAccentIndex(for: color), forKey: "AppleAccentColor")
        defaults.set(String(format: "%f %f %f Other", color.redComponent, color.greenComponent, color.blueComponent),
                     forKey: "AppleHighlightColor")
    }

    /// macOS's accent choices: -1 graphite, 0 red, 1 orange, 2 yellow, 3 green, 4 blue, 5 purple, 6 pink.
    private static func systemAccentIndex(for color: NSColor) -> Int {
        if color.saturationComponent < 0.2 { return -1 }
        let hue = color.hueComponent * 360
        switch hue {
        case ..<15: return 0
        case ..<40: return 1
        case ..<65: return 2
        case ..<170: return 3
        case ..<255: return 4
        case ..<300: return 5
        case ..<345: return 6
        default: return 0
        }
    }
}

/// Rebuilds its content whenever the theme changes, so every view picks up the new colours.
struct ThemedRoot<Content: View>: View {
    @ObservedObject private var manager = ThemeManager.shared
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content.id(manager.palette.id)
    }
}

// MARK: - Themes window

/// A small floating window with every theme. Click one to apply it straight away; the window
/// stays open so you can try several.
final class ThemePickerController: NSObject, NSWindowDelegate {
    private var panel: NSPanel?

    func show() {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        if !panel.isVisible { panel.center() }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 452, height: 520),
                            styleMask: [.titled, .closable, .resizable, .utilityWindow, .fullSizeContentView],
                            backing: .buffered, defer: false)
        panel.title = "Themes"
        panel.titlebarAppearsTransparent = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.minSize = NSSize(width: 320, height: 300)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: ThemePickerView())
        panel.setFrameAutosaveName("DorisThemes")
        return panel
    }
}

struct ThemePickerView: View {
    @ObservedObject private var manager = ThemeManager.shared

    private let columns = [GridItem(.adaptive(minimum: 128, maximum: 180), spacing: 12)]

    var body: some View {
        let current = manager.palette
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Themes")
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                        Spacer()
                        Text("\(current.name)")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.hex(current.accent))
                    }
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(Palette.all) { palette in
                            ThemeSwatch(palette: palette, selected: palette.id == current.id)
                                .id(palette.id)
                                .onTapGesture { manager.select(palette) }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 30)
                .padding(.bottom, 16)
            }
            .onAppear { proxy.scrollTo(current.id, anchor: .center) }
        }
        .background(Theme.hex(current.chrome))
        .environment(\.colorScheme, current.isDark ? .dark : .light)
    }
}

/// A small picture of Doris in a theme: sidebar, header with its gradient line, a note card and a to-do.
struct ThemeSwatch: View {
    let palette: Palette
    let selected: Bool
    @State private var hovering = false

    private func c(_ hex: Int) -> Color { Theme.hex(hex) }
    private var line: Color { palette.isDark ? .white.opacity(0.75) : .black.opacity(0.6) }
    private var faint: Color { palette.isDark ? .white.opacity(0.25) : .black.opacity(0.2) }

    var body: some View {
        let gradient = LinearGradient(colors: palette.stops.map(c), startPoint: .leading, endPoint: .trailing)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 0) {
                // Sidebar, with a selected row.
                VStack(alignment: .leading, spacing: 4) {
                    RoundedRectangle(cornerRadius: 2).fill(c(palette.accent).opacity(0.3)).frame(height: 6)
                        .overlay(alignment: .leading) { Capsule().fill(gradient).frame(width: 2) }
                    RoundedRectangle(cornerRadius: 2).fill(faint).frame(width: 18, height: 4)
                    RoundedRectangle(cornerRadius: 2).fill(faint).frame(width: 22, height: 4)
                    Spacer(minLength: 0)
                }
                .padding(5)
                .frame(width: 36)
                .frame(maxHeight: .infinity)
                .background(c(palette.sidebar))

                VStack(spacing: 0) {
                    c(palette.chrome).frame(height: 10)
                    gradient.frame(height: 2)
                    VStack(alignment: .leading, spacing: 5) {
                        // A note card.
                        HStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 2).fill(c(palette.note).opacity(0.8)).frame(width: 7, height: 7)
                            RoundedRectangle(cornerRadius: 2).fill(line).frame(width: 34, height: 3)
                        }
                        .padding(4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(c(palette.raised), in: RoundedRectangle(cornerRadius: 3))
                        // A done to-do and an open one.
                        HStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 2).fill(gradient).frame(width: 7, height: 7)
                            RoundedRectangle(cornerRadius: 2).fill(faint).frame(width: 30, height: 3)
                        }
                        HStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 2).strokeBorder(faint, lineWidth: 1).frame(width: 7, height: 7)
                            RoundedRectangle(cornerRadius: 2).fill(line).frame(width: 40, height: 3)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(c(palette.list))
                }
            }
            .frame(height: 76)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(selected ? AnyShapeStyle(gradient)
                                           : AnyShapeStyle(Color.primary.opacity(hovering ? 0.35 : 0.12)),
                                  lineWidth: selected ? 2 : 1)
            )
            .shadow(color: selected ? c(palette.accent).opacity(0.35) : .clear, radius: 6)
            .scaleEffect(hovering && !selected ? 1.03 : 1)
            .animation(.easeOut(duration: 0.12), value: hovering)

            HStack(spacing: 4) {
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(c(palette.accent))
                }
                Text(palette.name)
                    .lineLimit(1)
                if !palette.isDark {
                    Text("Light")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                }
            }
            .font(.system(size: 11, weight: selected ? .semibold : .regular, design: .rounded))
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .help("Use the \(palette.name) theme")
    }
}
