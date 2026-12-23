import AppKit
import SwiftUI

/// The text of the quick note being written. It survives closing the panel, so nothing typed is lost.
final class QuickNoteDraft: ObservableObject {
    @Published var text = ""
    var isEmpty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

/// A small floating panel for jotting a note from any app without bringing up the main window.
/// ⌘Return saves it to the Inbox; Esc (or clicking elsewhere) hides it and keeps the draft.
final class QuickNotePanelController: NSObject, NSWindowDelegate {
    private let store: Store
    private let draft = QuickNoteDraft()
    private var panel: QuickNotePanel?

    init(store: Store) {
        self.store = store
    }

    func toggle() {
        if let panel, panel.isVisible { hide() } else { show() }
    }

    func show() {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        position(panel)
        panel.makeKeyAndOrderFront(nil)
        focusEditor(in: panel)
    }

    func hide() {
        panel?.orderOut(nil)
    }

    private func save() {
        let body = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { NSSound.beep(); return }
        let id = store.newNote(folderID: nil, tagIDs: [])
        if let i = store.notes.firstIndex(where: { $0.id == id }) { store.notes[i].body = body }
        draft.text = ""
        hide()
    }

    private func makePanel() -> QuickNotePanel {
        let panel = QuickNotePanel(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 240),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = "Quick Note"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.minSize = NSSize(width: 320, height: 160)
        panel.delegate = self
        panel.onCancel = { [weak self] in self?.hide() }
        panel.contentView = NSHostingView(
            rootView: ThemedRoot {
                QuickNoteView(draft: draft,
                              onSave: { [weak self] in self?.save() },
                              onClose: { [weak self] in self?.hide() })
            }
        )
        panel.setFrameAutosaveName("DorisQuickNote")
        return panel
    }

    /// First time: centred, a little above the middle of the screen with the pointer, like Spotlight.
    /// After that it opens wherever it was last left.
    private func position(_ panel: NSPanel) {
        guard UserDefaults.standard.string(forKey: "NSWindow Frame DorisQuickNote") == nil else { return }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { panel.center(); return }
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: visible.midX - size.width / 2,
                                     y: visible.minY + visible.height * 0.62 - size.height / 2))
    }

    /// Puts the cursor in the text, at the end of any draft.
    private func focusEditor(in panel: NSPanel) {
        DispatchQueue.main.async {
            guard let textView = panel.contentView.flatMap(Self.findTextView) else { return }
            Spelling.apply(to: textView)
            panel.makeFirstResponder(textView)
            textView.setSelectedRange(NSRange(location: (textView.string as NSString).length, length: 0))
        }
    }

    private static func findTextView(in view: NSView) -> NSTextView? {
        if let textView = view as? NSTextView { return textView }
        for sub in view.subviews {
            if let found = findTextView(in: sub) { return found }
        }
        return nil
    }

    /// Clicking into another window or app tucks the panel away; the draft stays.
    func windowDidResignKey(_ notification: Notification) {
        hide()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        hide()
        return false
    }
}

/// A panel that can take typing without activating Doris, and closes on Esc.
final class QuickNotePanel: NSPanel {
    var onCancel: () -> Void = {}
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onCancel() }
}

struct QuickNoteView: View {
    @ObservedObject var draft: QuickNoteDraft
    let onSave: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "square.and.pencil")
                    .foregroundStyle(Theme.note)
                Text("Quick Note")
                    .font(.headline)
                Spacer()
                Text("Saves to Inbox")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            // Leave room for the window's close button on the left.
            .padding(.leading, 70)
            .padding(.trailing, 14)
            .frame(height: 28)

            ZStack(alignment: .topLeading) {
                TextEditor(text: $draft.text)
                    .font(.system(size: NoteStyler.bodySize))
                    .lineSpacing(NoteStyler.lineSpacing)
                    .scrollContentBackground(.hidden)
                if draft.text.isEmpty {
                    Text("Write a note…")
                        .font(.system(size: NoteStyler.bodySize))
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 6)

            Divider()

            HStack {
                Text("Esc to close and keep the draft")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", action: onClose)
                Button("Save Note", action: onSave)
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(.borderedProminent)
                    .disabled(draft.isEmpty)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .background(Theme.editor)
        .tint(Theme.accent)
        .fontDesign(.rounded)
    }
}
