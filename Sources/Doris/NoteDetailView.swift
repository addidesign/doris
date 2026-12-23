import SwiftUI

/// An open note: a bar with its folder and labels, then the editor.
struct NoteDetailView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var state: AppState
    let noteID: UUID
    /// In a narrow window the note replaces the list, so it gets a Back button instead of Close.
    let compact: Bool
    /// The AI chat beside the note (⇧⌘J). Stays open or closed for every note until toggled.
    @AppStorage("noteChatOpen") private var chatOpen = false

    var body: some View {
        HStack(spacing: 0) {
            note
            if chatOpen {
                Theme.hairline.frame(width: 1)
                NoteChatPanel(chat: NoteChats.shared.chat(for: noteID)) { chatOpen = false }
                    .frame(width: compact ? 280 : 330)
            }
        }
        .background(Theme.editor)
        .id(noteID)
        .onDisappear { if state.focusNoteID == noteID { state.focusNoteID = nil } }
    }

    private var note: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button(action: close) {
                    if compact && !state.focusMode {
                        Label(store.title(for: state.filter), systemImage: "chevron.left")
                            .lineLimit(1)
                    } else {
                        Image(systemName: "xmark")
                    }
                }
                .buttonStyle(.borderless)
                .keyboardShortcut("[", modifiers: .command)
                .help(compact ? "Back to the list (⌘[)" : "Close note (⌘[)")

                Divider().frame(height: 14)

                Menu {
                    FolderMenuItems(ref: .note(noteID))
                } label: {
                    Label(store.folderPath(store.folderID(of: .note(noteID))), systemImage: "folder")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Move to another folder")

                Spacer(minLength: 0)

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { chatOpen.toggle() }
                } label: {
                    Image(systemName: "sparkles")
                        .foregroundStyle(chatOpen ? AnyShapeStyle(Theme.gradient) : AnyShapeStyle(.secondary))
                }
                .buttonStyle(.borderless)
                .keyboardShortcut("j", modifiers: [.command, .shift])
                .help(chatOpen ? "Close the AI chat (⇧⌘J)" : "Chat about this note with Claude or ChatGPT (⇧⌘J)")

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { state.focusMode.toggle() }
                } label: {
                    Image(systemName: state.focusMode
                          ? "arrow.down.right.and.arrow.up.left"
                          : "arrow.up.left.and.arrow.down.right")
                }
                .buttonStyle(.borderless)
                .help(state.focusMode ? "Leave focus mode (⇧⌘F or Esc)" : "Focus on this note (⇧⌘F)")

                Menu {
                    if let note = store.notes.first(where: { $0.id == noteID }) {
                        Button("Turn into To-Do") { turnIntoTodo(note: note, store: store, state: state) }
                        Divider()
                        Button("Move to Bin…", role: .destructive) { state.pendingDelete = .toBin(.note(noteID)) }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("More")
            }
            .font(.caption)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Theme.chrome)

            Theme.hairline.frame(height: 1)

            NoteHeader(noteID: noteID, focusTitle: focusTitle)
                .frame(maxWidth: state.focusMode ? 720 : .infinity)
                .frame(maxWidth: .infinity)

            NoteEditor(noteID: noteID, autoFocus: (state.focusNoteID == noteID && !focusTitle) || state.focusMode,
                       focusToken: state.focusNoteBody) {
                // Esc in the editor leaves focus mode.
                guard state.focusMode else { return false }
                withAnimation(.easeInOut(duration: 0.2)) { state.focusMode = false }
                return true
            }
            // In focus mode, keep lines a comfortable reading length.
            .frame(maxWidth: state.focusMode ? 720 : .infinity)
            .frame(maxWidth: .infinity)
        }
    }

    /// A new note without a title starts in its title field; otherwise the cursor goes in the text.
    private var focusTitle: Bool {
        state.focusNoteID == noteID && !(store.notes.first { $0.id == noteID }?.hasOwnTitle ?? false)
    }

    private func close() {
        state.openNoteID = nil
        state.focusNewTodo += 1
    }
}

/// The list, plus the open note beside it (wide window) or instead of it (narrow window).
/// Focus mode shows only the note. The Bin has its own view.
struct MainArea: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var state: AppState

    static let wideEnough: CGFloat = 560

    var body: some View {
        GeometryReader { geo in
            let openID = state.openNoteID.flatMap { id in store.notes.contains { $0.id == id } ? id : nil }
            if state.filter == .bin {
                BinView()
            } else if let openID, state.focusMode {
                NoteDetailView(noteID: openID, compact: false)
            } else if state.isBoard(state.filter) {
                // A board needs the width, so an open note takes the whole area, with a Back button.
                if let openID {
                    NoteDetailView(noteID: openID, compact: true)
                } else {
                    KanbanBoardView()
                }
            } else if let openID {
                if geo.size.width >= Self.wideEnough {
                    // The list's width is the person's choice, as long as the note keeps enough room.
                    let maxList = max(AppState.minListWidth, geo.size.width - AppState.minNoteWidth - ResizeHandle.gutterWidth)
                    HStack(spacing: 0) {
                        ItemListView()
                            .frame(width: min(max(state.listWidth, AppState.minListWidth), maxList))
                        ResizeHandle(width: $state.listWidth,
                                     range: AppState.minListWidth...maxList,
                                     standardWidth: AppState.defaultListWidth,
                                     help: "Drag to resize the list. Double-click for the standard width.")
                        NoteDetailView(noteID: openID, compact: false)
                    }
                } else {
                    NoteDetailView(noteID: openID, compact: true)
                }
            } else {
                ItemListView()
            }
        }
    }
}
