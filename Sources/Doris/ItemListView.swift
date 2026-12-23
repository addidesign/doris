import SwiftUI

/// Everything in the selected folder or label: open to-dos, then notes, then completed to-dos.
/// To-dos can be added and edited right in the list, and dragged into order.
struct ItemListView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var state: AppState

    @State private var newTitle = ""
    @FocusState private var inputFocused: Bool
    @AppStorage("showCompleted") private var showCompleted = true

    var body: some View {
        let filter = state.filter
        let entries = store.entries(for: filter, showing: state.kindFilter, search: state.search)
        let completed = state.kindFilter == .notes ? [] : store.completedTodos(for: filter, search: state.search)
        let sections = store.sections(entries, by: state.grouping)
        let showHeaders = store.showsHeaders(sections, grouping: state.grouping, filter: filter)
        let openTodoCount = entries.filter { $0.todo != nil }.count
        let noteCount = entries.count - openTodoCount
        let canAddTodos = state.kindFilter != .notes && state.search.isEmpty

        VStack(spacing: 0) {
            addBar
            Divider()

            if entries.isEmpty && completed.isEmpty && !canAddTodos {
                EmptyState(symbol: state.search.isEmpty ? "tray" : "magnifyingglass",
                           title: state.search.isEmpty ? "No notes in \(store.title(for: filter)) yet" : "No matches",
                           subtitle: state.search.isEmpty ? "Press ⇧⌘N to write one." : "Try other words.")
                    .contentShape(Rectangle())
                    .contextMenu { NewItemHereMenuItems() }
            } else {
                ScrollViewReader { proxy in
                    List {
                        if entries.isEmpty {
                            // An empty folder still gets a place to start typing.
                            Section {
                                AddTodoRow(sectionID: "", after: nil)
                                    .listRowSeparator(.hidden)
                            } footer: {
                                Text("Nothing in \(store.title(for: filter)) yet. Add a to-do, or press ⇧⌘N for a note.")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                        }

                        ForEach(sections) { section in
                            Section {
                                let todos = section.items.compactMap(\.todo)
                                let ids = todos.map(\.id)
                                ForEach(todos) { todo in
                                    TodoRow(todo: todo, showFolder: false, siblings: ids)
                                        .listRowSeparator(.hidden)
                                }
                                .onMove { store.moveTodos(in: ids, from: $0, to: $1) }

                                if canAddTodos {
                                    AddTodoRow(sectionID: section.id, after: ids.last)
                                        .listRowSeparator(.hidden)
                                }

                                ForEach(section.items.compactMap(\.note)) { note in
                                    NoteListRow(note: note)
                                        .listRowSeparator(.hidden)
                                        .listRowInsets(EdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8))
                                }
                            } header: {
                                if showHeaders {
                                    SectionHeader(section: section)
                                        .contextMenu { NewItemHereMenuItems(sectionID: section.id) }
                                }
                            }
                        }

                        if !completed.isEmpty {
                            Section {
                                if showCompleted {
                                    ForEach(completed) { todo in
                                        TodoRow(todo: todo, showFolder: true, siblings: [])
                                            .listRowSeparator(.hidden)
                                    }
                                }
                            } header: {
                                completedHeader(count: completed.count, filter: filter)
                            }
                        }
                    }
                    .listStyle(.inset)
                    .scrollContentBackground(.hidden)
                    // Right-click on empty space in the list.
                    .contextMenu { NewItemHereMenuItems() }
                    .onChange(of: state.revealTodoID) { id in
                        guard let id else { return }
                        withAnimation { proxy.scrollTo(id, anchor: .center) }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                            if state.revealTodoID == id { state.revealTodoID = nil }
                        }
                    }
                }
            }

            Divider()
            Text(footer(todos: openTodoCount, notes: noteCount))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
        }
        .background(Theme.list)
        .onAppear {
            guard state.openNoteID == nil && state.editingTodoID == nil else { return }
            // After the window is up, or the search box takes the cursor as the first field.
            DispatchQueue.main.async { inputFocused = true }
        }
        .onChange(of: state.focusNewTodo) { _ in inputFocused = true }
    }

    private func completedHeader(count: Int, filter: Filter) -> some View {
        HStack {
            Button {
                withAnimation { showCompleted.toggle() }
            } label: {
                Label("Completed (\(count))", systemImage: showCompleted ? "chevron.down" : "chevron.right")
            }
            .buttonStyle(.plain)
            Spacer()
            Button("Clear") {
                state.pendingDelete = .completedToBin(filter, count: store.completedIDs(in: filter).count)
            }
            .buttonStyle(.link)
            .font(.caption)
            .help("Move the completed to-dos shown here to the Bin")
        }
    }

    private var addBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "plus")
                .font(.system(size: 10, weight: .heavy))
                .foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .background(Theme.gradientDiagonal, in: RoundedRectangle(cornerRadius: 5))
            TextField(placeholder, text: $newTitle)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .focused($inputFocused)
                .onSubmit(addTodo)

            // ⌘↩ in the field makes a note instead of a to-do.
            Button("Add as Note", action: addNote)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!inputFocused)
                .frame(width: 0, height: 0)
                .opacity(0)
                .accessibilityHidden(true)

            Button(action: addNote) {
                Image(systemName: "square.and.pencil")
                    .foregroundStyle(Theme.note)
            }
            .buttonStyle(.borderless)
            .help("New note (⇧⌘N). Or type a title and press ⌘↩.")
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .modifier(ThemedFieldBackground(focused: inputFocused))
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
    }

    private var placeholder: String {
        switch state.filter {
        case .all, .unfiled, .bin: return "Add a to-do…"
        case .folder, .tag: return "Add a to-do to \(store.title(for: state.filter))…"
        }
    }

    private func footer(todos: Int, notes: Int) -> String {
        var parts: [String] = []
        if state.kindFilter != .notes { parts.append(todos == 1 ? "1 to-do left" : "\(todos) to-dos left") }
        if state.kindFilter != .todos { parts.append(notes == 1 ? "1 note" : "\(notes) notes") }
        return parts.joined(separator: " · ")
    }

    private func addTodo() {
        let target = store.defaults(for: state.filter)
        let title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        if state.kindFilter == .notes { state.kindFilter = .all }
        withAnimation { store.addTodo(title, folderID: target.folderID, tagIDs: target.tagIDs) }
        newTitle = ""
        inputFocused = true
    }

    private func addNote() {
        let title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        newTitle = ""
        store.createNote(in: state, title: title)
    }
}

// MARK: - Rows

/// "+ Add to-do" at the end of a section's to-dos. Click it to start typing a new one there.
struct AddTodoRow: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var state: AppState
    /// The section it sits in, which decides the new to-do's folder or label ("" = the sidebar's choice).
    let sectionID: String
    /// The section's last to-do; the new one goes right after it.
    let after: UUID?
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "plus")
                .font(.system(size: 12, weight: .medium))
                .frame(width: 16)
            Text("Add to-do")
                .font(.system(size: 13))
            Spacer()
        }
        .foregroundStyle(hovering ? Theme.accent : Color.secondary.opacity(0.7))
        .padding(.vertical, 2)
        .padding(.leading, 14)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture {
            let target = store.newTodoTarget(sectionID: sectionID, filter: state.filter)
            let id = store.insertTodo(after: after, folderID: target.folderID, tagIDs: target.tagIDs)
            state.editingTodoID = id
        }
        .help("Add a to-do here")
        .contextMenu { NewItemHereMenuItems(sectionID: sectionID, todoAfter: after) }
    }
}

struct TodoRow: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var state: AppState
    let todo: TodoItem
    /// Shows which folder the to-do is in (used in Completed, which isn't split by folder).
    let showFolder: Bool
    /// The to-dos in the same section, in order (for Return-to-add and Move Up / Down).
    let siblings: [UUID]

    @State private var hovering = false
    @FocusState private var editing: Bool

    private var isRevealed: Bool { state.revealTodoID == todo.id }

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            // Drag handle: shows on hover; drag the row to reorder.
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.tertiary)
                .frame(width: 10)
                .padding(.top, 4)
                .opacity(hovering && !todo.done && siblings.count > 1 ? 1 : 0)
                .help("Drag to reorder")

            Button {
                withAnimation { store.toggle(todo.id) }
            } label: {
                AccentCheckbox(done: todo.done)
                    .padding(.top, 1)
            }
            .buttonStyle(.plain)
            .help(todo.done ? "Mark as not done" : "Mark as done")

            VStack(alignment: .leading, spacing: 3) {
                TextField("New to-do", text: store.titleBinding(todo.id), axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .strikethrough(todo.done)
                    .foregroundStyle(todo.done ? .secondary : .primary)
                    .focused($editing)
                    .onSubmit(submit)

                let midway = [.blocked, .inProgress, .testing].contains(todo.stage)
                if showFolder && todo.folderID != nil || !todo.tagIDs.isEmpty || midway {
                    HStack(spacing: 6) {
                        if midway { StageChip(stage: todo.stage) }
                        if showFolder && todo.folderID != nil {
                            Label(store.folderPath(todo.folderID), systemImage: "folder")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        TagChips(ids: todo.tagIDs)
                    }
                }
            }

            Spacer(minLength: 0)

            Menu {
                TodoMenuItems(todo: todo, siblings: siblings)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .opacity(hovering ? 1 : 0)
            .help("Folder, labels and more")

            Button {
                state.pendingDelete = .toBin(.todo(todo.id))
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .opacity(hovering ? 1 : 0)
            .help("Move to Bin")
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 2)
        .background(isRevealed ? Theme.accent.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 6))
        .animation(.easeOut(duration: 0.3), value: isRevealed)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .contextMenu { TodoMenuItems(todo: todo, siblings: siblings) }
        .onAppear(perform: takeFocusIfAsked)
        .onChange(of: state.editingTodoID) { _ in takeFocusIfAsked() }
        .onChange(of: editing) { focused in
            if !focused {
                if state.editingTodoID == todo.id { state.editingTodoID = nil }
                // A to-do left empty is dropped (it never had any content, so it skips the Bin).
                store.removeTodoIfEmpty(todo.id)
            }
        }
    }

    private func takeFocusIfAsked() {
        guard state.editingTodoID == todo.id else { return }
        DispatchQueue.main.async { editing = true }
    }

    /// Return starts a new to-do right below; Return on an empty one stops adding.
    private func submit() {
        let title = store.todos.first { $0.id == todo.id }?.title ?? ""
        guard !todo.done, !title.trimmingCharacters(in: .whitespaces).isEmpty else {
            editing = false
            return
        }
        let id = store.insertTodo(after: todo.id, folderID: todo.folderID, tagIDs: todo.tagIDs)
        state.editingTodoID = id
    }
}

/// Right-click and ••• menu for a to-do.
struct TodoMenuItems: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var state: AppState
    let todo: TodoItem
    var siblings: [UUID] = []

    var body: some View {
        let position = siblings.firstIndex(of: todo.id)
        // A new to-do goes right below this one, with the same folder and labels.
        NewItemMenuItems(folderID: todo.folderID, tagIDs: todo.tagIDs, todoAfter: todo.done ? nil : todo.id)
        Divider()
        Button(todo.done ? "Mark as Not Done" : "Mark as Done") { withAnimation { store.toggle(todo.id) } }
        if let position, siblings.count > 1 {
            Divider()
            Button("Move Up") {
                withAnimation { store.moveTodos(in: siblings, from: IndexSet(integer: position), to: position - 1) }
            }
            .disabled(position == 0)
            Button("Move Down") {
                withAnimation { store.moveTodos(in: siblings, from: IndexSet(integer: position), to: position + 2) }
            }
            .disabled(position == siblings.count - 1)
        }
        Menu("Stage") {
            ForEach(TodoStage.allCases) { stage in
                Button(todo.stage == stage ? "✓ \(stage.title)" : stage.title) {
                    withAnimation { store.setStage(todo.id, stage) }
                }
            }
        }
        Divider()
        OrganizeMenus(ref: .todo(todo.id))
        Button("Turn into Note") {
            guard let id = store.turnTodoIntoNote(todo.id) else { return }
            if state.kindFilter == .todos { state.kindFilter = .all }
            state.openNoteID = id
        }
        Divider()
        Button("Move to Bin…", role: .destructive) { state.pendingDelete = .toBin(.todo(todo.id)) }
    }
}

/// Right-click menu for a note.
struct NoteMenuItems: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var state: AppState
    let note: Note

    var body: some View {
        NewItemMenuItems(folderID: note.folderID, tagIDs: note.tagIDs)
        Divider()
        Button("Open") { state.openNoteID = note.id }
        Divider()
        OrganizeMenus(ref: .note(note.id))
        Button("Turn into To-Do") { turnIntoTodo(note: note, store: store, state: state) }
        Divider()
        Button("Move to Bin…", role: .destructive) { state.pendingDelete = .toBin(.note(note.id)) }
    }
}

/// A note in the middle list: one compact line with its title, the start of its text,
/// colour dots for its labels and the date it was last edited. Drag it to reorder.
struct NoteListRow: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var state: AppState
    let note: Note
    @State private var hovering = false

    private var isOpen: Bool { state.openNoteID == note.id }

    var body: some View {
        let tags = store.tags(for: note.tagIDs)
        HStack(spacing: 7) {
            Image(systemName: "note.text")
                .font(.system(size: 11))
                .foregroundStyle(Theme.note)
                .frame(width: 16)
            Text(note.title)
                .font(.system(size: 13, weight: isOpen ? .semibold : .medium))
                .lineLimit(1)
                .layoutPriority(1)
            Text(note.preview)
                .font(.system(size: 12))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
            Spacer(minLength: 4)
            if !tags.isEmpty {
                HStack(spacing: 3) {
                    ForEach(tags) { tag in
                        Circle().fill(tag.color.color).frame(width: 6, height: 6)
                    }
                }
                .help(tags.map(\.name).joined(separator: ", "))
            }
            Text(note.updatedAt, format: .dateTime.month(.abbreviated).day())
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isOpen ? Theme.selection : hovering ? Theme.raised.opacity(0.7) : .clear)
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { state.openNoteID = note.id }
        // Drag onto another note to reorder (the others move aside as you go),
        // or onto a folder in the sidebar to move it there.
        .onDrag {
            state.draggingFolderID = nil
            state.draggingNoteID = note.id
            return NSItemProvider(object: (NoteReorderDrop.prefix + note.id.uuidString) as NSString)
        }
        .onDrop(of: [.text], delegate: NoteReorderDrop(target: note.id, sameFolderOnly: false,
                                                       store: store, state: state))
        .contextMenu { NoteMenuItems(note: note) }
        .help(note.title)
    }
}

func turnIntoTodo(note: Note, store: Store, state: AppState) {
    if state.kindFilter == .notes { state.kindFilter = .all }
    let removed = store.turnNoteIntoTodo(note.id)
    if removed, state.openNoteID == note.id { state.openNoteID = nil }
}

extension Store {
    /// Makes a note where the sidebar points, opens it and puts the cursor in it.
    @discardableResult
    func createNote(in state: AppState, title: String = "") -> UUID {
        let target = defaults(for: state.filter)
        return startNote(folderID: target.folderID, tagIDs: target.tagIDs, state: state, title: title)
    }

    /// Starts a new, empty to-do and puts the cursor in it. The list switches to `filter` if given,
    /// otherwise it stays put unless it wouldn't show the new to-do, in which case it goes to its folder.
    func startTodo(folderID: UUID?, tagIDs: [UUID], after anchor: UUID? = nil,
                   showing filter: Filter? = nil, state: AppState) {
        show(folderID: folderID, tagIDs: tagIDs, filter: filter, state: state)
        if state.kindFilter == .notes { state.kindFilter = .all }
        state.openNoteID = nil
        state.editingTodoID = insertTodo(after: anchor, folderID: folderID, tagIDs: tagIDs)
    }

    /// Makes a note, opens it and puts the cursor in it. The list moves as for `startTodo`.
    @discardableResult
    func startNote(folderID: UUID?, tagIDs: [UUID], showing filter: Filter? = nil,
                   state: AppState, title: String = "") -> UUID {
        show(folderID: folderID, tagIDs: tagIDs, filter: filter, state: state)
        let id = newNote(folderID: folderID, tagIDs: tagIDs)
        if !title.isEmpty, let i = notes.firstIndex(where: { $0.id == id }) { notes[i].ownTitle = title }
        if state.kindFilter == .todos { state.kindFilter = .all }
        state.focusNoteID = id
        state.openNoteID = id
        return id
    }

    private func show(folderID: UUID?, tagIDs: [UUID], filter: Filter?, state: AppState) {
        if let filter {
            state.filter = filter
        } else if !shows(folderID: folderID, tagIDs: tagIDs, in: state.filter) {
            state.filter = Filter.forFolder(folderID)
        }
        state.search = ""
        // Open the folder in the sidebar so the new item shows there too.
        state.collapsedFolders.remove(folderID ?? AppState.inboxKey)
    }

    /// Whether an item in this folder with these labels appears in the list for `filter`.
    func shows(folderID: UUID?, tagIDs: [UUID], in filter: Filter) -> Bool {
        switch filter {
        case .all: return true
        case .unfiled: return folderID == nil
        case .folder(let id): return folderID.map { folderAndDescendants(id).contains($0) } ?? false
        case .tag(let id): return tagIDs.contains(id)
        case .bin: return false
        }
    }
}

extension Filter {
    /// The list for a folder, or the Inbox for nil.
    static func forFolder(_ id: UUID?) -> Filter { id.map(Filter.folder) ?? .unfiled }
}

/// "New To-Do", "New Note", "New Folder" and (in a folder) "New Subfolder" for a right-click menu. The new item goes into `folderID` with `tagIDs`;
/// the to-do goes right after `todoAfter` if given. `filter` is the list to switch to (nil: stay if it shows the item).
struct NewItemMenuItems: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var state: AppState
    let folderID: UUID?
    var tagIDs: [UUID] = []
    var todoAfter: UUID? = nil
    var filter: Filter? = nil

    var body: some View {
        Button("New To-Do") {
            store.startTodo(folderID: folderID, tagIDs: tagIDs, after: todoAfter, showing: filter, state: state)
        }
        Button("New Note") {
            store.startNote(folderID: folderID, tagIDs: tagIDs, showing: filter, state: state)
        }
        Divider()
        Button("New Folder…") { state.editRequest = .newFolder(parentID: nil, moving: nil) }
        // A subfolder of the folder this menu is about (none for the Inbox or a label).
        if let folderID, let folder = store.folder(folderID) {
            Button("New Subfolder in “\(folder.name)”…") {
                state.collapsedFolders.remove(folderID)
                state.editRequest = .newFolder(parentID: folderID, moving: nil)
            }
        }
    }
}

/// The same, for the folder or label the list is showing (or a section of it).
struct NewItemHereMenuItems: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var state: AppState
    var sectionID = ""
    var todoAfter: UUID? = nil

    var body: some View {
        let target = store.newTodoTarget(sectionID: sectionID, filter: state.filter == .bin ? .all : state.filter)
        NewItemMenuItems(folderID: target.folderID, tagIDs: target.tagIDs, todoAfter: todoAfter)
    }
}

struct EmptyState: View {
    let symbol: String
    let title: String
    let subtitle: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(Theme.gradientDiagonal)
                .opacity(0.8)
            Text(title).font(.headline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Text(subtitle).font(.callout).foregroundStyle(.tertiary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}
