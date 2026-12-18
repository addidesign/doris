import AppKit
import Combine
import SwiftUI

/// Mini mode: the main window is put away and Doris shows as a small icon that floats above
/// everything in the top-right corner of the screen. Click the icon to bring the window back.
final class MiniIconController {
    private let store: Store
    private let onOpen: () -> Void
    private let menu: () -> NSMenu
    private var panel: NSPanel?
    private var screenObserver: Any?

    static let size: CGFloat = 64
    /// Gap between the icon and the screen's edges (below the menu bar).
    static let margin: CGFloat = 12

    init(store: Store, onOpen: @escaping () -> Void, menu: @escaping () -> NSMenu) {
        self.store = store
        self.onOpen = onOpen
        self.menu = menu
    }

    /// Shows the icon in the top-right corner of `screen`.
    func show(on screen: NSScreen?) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        place(panel, on: screen)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            panel.animator().alphaValue = 1
        }
        // Keep it in the corner if displays are added, removed or rearranged.
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self, weak panel] _ in
            guard let self, let panel else { return }
            self.place(panel, on: panel.screen)
        }
    }

    func hide() {
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
        panel?.orderOut(nil)
    }

    private func place(_ panel: NSPanel, on screen: NSScreen?) {
        guard let visible = (screen ?? NSScreen.main)?.visibleFrame else { return }
        panel.setFrameOrigin(NSPoint(x: visible.maxX - Self.size - Self.margin,
                                     y: visible.maxY - Self.size - Self.margin))
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: Self.size, height: Self.size),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .floating       // always above other windows, whatever Always on Top is set to
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false       // the icon draws its own
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let hover = MiniIconHover()
        let icon = MiniIconClickView(onClick: onOpen, menu: menu, hover: hover)
        let hosting = NSHostingView(rootView: MiniIconView(hover: hover).environmentObject(store))
        hosting.frame = icon.bounds
        hosting.autoresizingMask = [.width, .height]
        icon.addSubview(hosting)
        icon.toolTip = "Open Doris (\(AppDelegate.hotKeyDescription))"
        panel.contentView = icon
        return panel
    }
}

/// Whether the pointer is over the icon. The click view tracks it; the drawing reacts to it.
private final class MiniIconHover: ObservableObject {
    @Published var inside = false
}

/// Takes all the clicks for the icon: a click opens Doris, a right-click shows a short menu.
private final class MiniIconClickView: NSView {
    private let onClick: () -> Void
    private let menuProvider: () -> NSMenu
    private let hover: MiniIconHover

    init(onClick: @escaping () -> Void, menu: @escaping () -> NSMenu, hover: MiniIconHover) {
        self.onClick = onClick
        self.menuProvider = menu
        self.hover = hover
        super.init(frame: NSRect(x: 0, y: 0, width: MiniIconController.size, height: MiniIconController.size))
        addTrackingArea(NSTrackingArea(rect: .zero,
                                       options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { hover.inside = true }
    override func mouseExited(with event: NSEvent) { hover.inside = false }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        hover.inside = false
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick() }
    }

    override func rightMouseDown(with event: NSEvent) {
        NSMenu.popUpContextMenu(menuProvider(), with: event, for: self)
    }
}

/// The app icon with a count of open to-dos.
private struct MiniIconView: View {
    @EnvironmentObject var store: Store
    @ObservedObject var hover: MiniIconHover

    private var hovering: Bool { hover.inside }

    var body: some View {
        let open = store.todos.filter { !$0.done }.count
        ZStack(alignment: .topTrailing) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 52, height: 52)
                .shadow(color: .black.opacity(0.35), radius: hovering ? 5 : 3, y: 2)
                .scaleEffect(hovering ? 1.08 : 1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if open > 0 {
                Text(open > 99 ? "99+" : "\(open)")
                    .font(.system(size: 11, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .frame(minWidth: 20, minHeight: 20)
                    .background(Capsule().fill(Color.red))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.9), lineWidth: 1.5))
                    .padding(2)
            }
        }
        .frame(width: MiniIconController.size, height: MiniIconController.size)
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}
