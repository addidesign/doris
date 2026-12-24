import SwiftUI

/// Docking the main window to the right-hand side of the screen: full height (between the menu bar
/// and the Dock), at a quarter, a third, half or two thirds of the screen's width. Clicking the same
/// size again puts the window back where it was.
enum DockWidth: CaseIterable {
    case quarter, third, half, twoThirds   // the order of the toolbar buttons

    var fraction: CGFloat {
        switch self {
        case .quarter: return 1.0 / 4.0
        case .third: return 1.0 / 3.0
        case .half: return 1.0 / 2.0
        case .twoThirds: return 2.0 / 3.0
        }
    }

    var name: String {
        switch self {
        case .quarter: return "a quarter"
        case .third: return "a third"
        case .half: return "half"
        case .twoThirds: return "two thirds"
        }
    }

    /// How it reads in the View menu.
    var menuTitle: String {
        switch self {
        case .quarter: return "Dock Right at a Quarter"
        case .third: return "Dock Right at a Third"
        case .half: return "Dock Right at Half"
        case .twoThirds: return "Dock Right at Two Thirds"
        }
    }

    /// The number key in its ⌃⌥⌘ shortcut.
    var key: String {
        switch self {
        case .quarter: return "4"
        case .third: return "3"
        case .half: return "2"
        case .twoThirds: return "6"
        }
    }
}

final class WindowDocker: NSObject, ObservableObject {
    static let shared = WindowDocker()

    /// The size the window is docked at, until it's moved or resized by hand.
    @Published private(set) var docked: DockWidth?
    private weak var window: NSWindow?
    private var frameBeforeDocking: NSRect?
    private var isDocking = false

    func attach(to window: NSWindow) {
        self.window = window
        for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(windowChanged), name: name, object: window)
        }
    }

    func toggle(_ width: DockWidth) {
        guard let window, !window.styleMask.contains(.fullScreen),
              let screen = window.screen ?? NSScreen.main else { return }

        if docked == width, let previous = frameBeforeDocking {
            move(window, to: previous)
            docked = nil
            frameBeforeDocking = nil
            return
        }
        if docked == nil { frameBeforeDocking = window.frame }
        let visible = screen.visibleFrame
        let w = min(visible.width, max(window.minSize.width, (visible.width * width.fraction).rounded()))
        move(window, to: NSRect(x: visible.maxX - w, y: visible.minY, width: w, height: visible.height))
        docked = width
    }

    private func move(_ window: NSWindow, to frame: NSRect) {
        isDocking = true
        window.setFrame(frame, display: true, animate: true)
        isDocking = false
    }

    /// Moved or resized by hand: no longer docked.
    @objc private func windowChanged() {
        guard !isDocking, docked != nil else { return }
        docked = nil
        frameBeforeDocking = nil
    }
}

/// The header's two docking buttons, each drawn as a little screen with its right-hand part filled.
struct DockButtons: View {
    @ObservedObject private var docker = WindowDocker.shared

    var body: some View {
        HStack(spacing: 2) {
            ForEach(DockWidth.allCases, id: \.self) { width in
                let active = docker.docked == width
                Button {
                    docker.toggle(width)
                } label: {
                    DockIcon(fraction: width.fraction, active: active)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(active
                      ? "Put the window back where it was"
                      : "Dock to the right of the screen at \(width.name) of its width, full height (⌃⌥⌘\(width.key))")
            }
        }
    }
}

struct DockIcon: View {
    let fraction: CGFloat
    let active: Bool

    var body: some View {
        let color: AnyShapeStyle = active ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.secondary)
        ZStack(alignment: .trailing) {
            RoundedRectangle(cornerRadius: 2.5)
                .strokeBorder(color, lineWidth: 1.3)
            RoundedRectangle(cornerRadius: 1.5)
                .fill(color)
                .frame(width: max(3, 16 * fraction))
                .padding(2.5)
        }
        .frame(width: 18, height: 13)
    }
}
