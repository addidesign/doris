import SwiftUI
import UniformTypeIdentifiers

// MARK: - Sidebar

/// Folders, labels and the Bin.
struct LibrarySidebar: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var state: AppState

    @AppStorage("foldersExpanded") private var foldersExpanded = true
    @AppStorage("labelsExpanded") private var labelsExpanded = true

    @State private var deletingFolder: Folder?
    @State private var deletingTag: Tag?

    var body: some View {
        List {
            row("All", symbol: "tray.full", filter: .all)
                .contextMenu { NewItemMenuItems(folderID: nil, filter: .all) }
            folderOrInbox(nil)

            Section {
                if foldersExpanded {
                    if store.folders.isEmpty {
                        Text("No folders yet")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    folderRows(parentID: nil)
                }
            } header: {
                sectionHeader("Folders", expanded: $foldersExpanded, help: "New folder") {
                    state.editRequest = .newFolder(parentID: nil, moving: nil)
                }
            }

            Section {
                if labelsExpanded {
                    if store.tags.isEmpty {
                        Text("No labels yet")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
                ForEach(labelsExpanded ? store.sortedTags : []) { tag in
                    row(tag.name, symbol: "tag.fill", color: tag.color.color, filter: .tag(tag.id))
                        .contextMenu {
                            NewItemMenuItems(folderID: nil, tagIDs: [tag.id], filter: .tag(tag.id))
                            Divider()
                            Button("Edit Label…") { state.editRequest = .editTag(tag.id) }
                            Divider()
                            Button("Delete Label…", role: .destructive) { deletingTag = tag }
                        }
                }
            } header: {
                sectionHeader("Labels", expanded: $labelsExpanded, help: "New label") {
                    state.editRequest = .newTag(applyTo: nil)
                }
            }

            Section {
                row("Bin", symbol: "trash", color: .secondary, filter: .bin)
                    .contextMenu {
                        Button("Empty Bin…", role: .destructive) {
                            state.pendingDelete = .emptyBin(count: store.binCount)
                        }
                        .disabled(store.binCount == 0)
                    }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .background(Theme.sidebar)
        // Right-click on empty space in the sidebar: new items go where the list is pointing.
        .contextMenu { NewItemHereMenuItems() }
        .alert("Delete folder “\(deletingFolder?.name ?? "")”?",
               isPresented: isPresent($deletingFolder), presenting: deletingFolder) { folder in
            Button("Delete", role: .destructive) { deleteFolder(folder) }
            Button("Cancel", role: .cancel) {}
        } message: { folder in
            Text(deleteMessage(folder))
        }
        .alert("Delete label “\(deletingTag?.name ?? "")”?",
               isPresented: isPresent($deletingTag), presenting: deletingTag) { tag in
            Button("Delete", role: .destructive) {
                if state.filter == .tag(tag.id) { state.filter = .all }
                store.deleteTag(tag.id)
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("The label is removed from every to-do and note. The items themselves are kept.")
        }
    }

    /// The folder tree. Each folder's open/closed state is saved in AppState,
    /// so it survives collapsing the sidebar and restarting the app.
    private func folderRows(parentID: UUID?) -> AnyView {
        AnyView(ForEach(store.childFolders(of: parentID)) { folder in
            folderOrInbox(folder)
        })
    }

    /// A folder (or the Inbox, for nil) that opens to show its subfolders, then its to-dos and notes.
    private func folderOrInbox(_ folder: Folder?) -> AnyView {
        let folderID = folder?.id
        let base = row(folder?.name ?? Store.inboxName, symbol: folder == nil ? "tray" : "folder",
                       filter: folderID.map(Filter.folder) ?? .unfiled)
            .contextMenu { folderMenu(folder) }
        // Folders can be dragged above, below or into other folders; notes can be dropped into them.
        // The Inbox takes drops but can't be dragged itself.
        let label: AnyView
        if let folderID {
            label = AnyView(base
                .onDrag {
                    state.draggingNoteID = nil
                    state.draggingFolderID = folderID
                    return NSItemProvider(object: (FolderDrop.prefix + folderID.uuidString) as NSString)
                }
                .modifier(FolderDropTarget(folderID: folderID)))
        } else {
            label = AnyView(base.modifier(FolderDropTarget(folderID: nil)))
        }
        let subfolders = folder == nil ? [] : store.childFolders(of: folderID)
        let files = store.files(inFolder: folderID, showing: state.kindFilter)
        if subfolders.isEmpty && files.isEmpty { return AnyView(label) }
        return AnyView(
            DisclosureGroup(isExpanded: state.isExpanded(folderID ?? AppState.inboxKey)) {
                if let folderID { folderRows(parentID: folderID) }
                ForEach(files) { entry in
                    SidebarFileRow(entry: entry)
                }
            } label: {
                label
            }
        )
    }

    private func row(_ title: String, symbol: String, color: Color? = nil, filter: Filter) -> some View {
        let count = filter == .bin ? store.binCount : store.count(filter, showing: state.kindFilter)
        let selected = state.sidebarSelection == .filter(filter)
        return HStack(spacing: 6) {
            Image(systemName: symbol)
                .foregroundStyle(color ?? Theme.accent)
                .frame(width: 16)
            Text(title)
                .lineLimit(1)
                .fontWeight(selected ? .semibold : .regular)
            Spacer(minLength: 4)
            if count > 0 {
                Text("\(count)")
                    .font(.system(size: 10, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(selected ? Theme.accent : .secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(selected ? Theme.accent.opacity(0.18) : Theme.raised, in: Capsule())
            }
        }
        .modifier(SidebarRowStyle(selected: selected) { state.select(.filter(filter), store: store) })
    }

    private func sectionHeader(_ title: String, expanded: Binding<Bool>, help: String,
                               add: @escaping () -> Void) -> some View {
        HStack(spacing: 4) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { expanded.wrappedValue.toggle() }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(expanded.wrappedValue ? 90 : 0))
                    SectionLabel(title: title)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(expanded.wrappedValue ? "Collapse \(title.lowercased())" : "Expand \(title.lowercased())")
            Spacer()
            Button(action: add) {
                Image(systemName: "plus")
            }
            .buttonStyle(.borderless)
            .help(help)
        }
    }

    /// Right-click menu for a folder, or the Inbox when nil.
    @ViewBuilder
    private func folderMenu(_ folder: Folder?) -> some View {
        NewItemMenuItems(folderID: folder?.id, filter: Filter.forFolder(folder?.id))
        if let folder {
            Divider()
            folderOnlyMenu(folder)
        }
    }

    @ViewBuilder
    private func folderOnlyMenu(_ folder: Folder) -> some View {
        Button("Rename…") { state.editRequest = .renameFolder(folder.id) }
        Menu("Move To") {
            Button(folder.parentID == nil ? "✓ Top Level" : "Top Level") { store.moveFolder(folder.id, into: nil) }
            Divider()
            ForEach(store.flattenedFolders(), id: \.folder.id) { entry in
                if store.canMoveFolder(folder.id, into: entry.folder.id) {
                    Button(indent(entry.depth) + entry.folder.name) {
                        store.moveFolder(folder.id, into: entry.folder.id)
                    }
                }
            }
        }
        Divider()
        Button("Delete Folder…", role: .destructive) { deletingFolder = folder }
    }

    private func deleteFolder(_ folder: Folder) {
        let doomed = store.folderAndDescendants(folder.id)
        if case .folder(let id) = state.filter, doomed.contains(id) {
            state.filter = folder.parentID.map(Filter.folder) ?? .all
        }
        if let open = state.openNoteID, let note = store.notes.first(where: { $0.id == open }),
           let folderID = note.folderID, doomed.contains(folderID) {
            state.openNoteID = nil
        }
        store.deleteFolder(folder.id)
    }

    private func deleteMessage(_ folder: Folder) -> String {
        let c = store.folderContents(folder.id)
        func count(_ n: Int, _ word: String) -> String? { n == 0 ? nil : "\(n) \(word)\(n == 1 ? "" : "s")" }
        let items = [count(c.todos, "to-do"), count(c.notes, "note")].compactMap { $0 }
        let subfolders = count(c.subfolders, "subfolder")
        if items.isEmpty && subfolders == nil { return "The folder is empty." }
        var parts: [String] = []
        if let subfolders { parts.append("Its \(subfolders) will be deleted too.") }
        if !items.isEmpty {
            parts.append("The \(items.joined(separator: " and ")) inside move to the Bin, where you can restore them to the Inbox.")
        }
        return parts.joined(separator: " ")
    }

    private func isPresent<T>(_ value: Binding<T?>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
    }
}

/// The sidebar when collapsed: a slim strip of icons. Hover for names.
struct SidebarRail: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var state: AppState

    static let width: CGFloat = 44

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 4) {
                    item("All", symbol: "tray.full", filter: .all)
                    item(Store.inboxName, symbol: "tray", filter: .unfiled)
                    if !store.folders.isEmpty {
                        Divider().padding(.horizontal, 8).padding(.vertical, 2)
                        ForEach(store.flattenedFolders(), id: \.folder.id) { entry in
                            item(store.folderPath(entry.folder.id), symbol: "folder.fill",
                                 filter: .folder(entry.folder.id), initial: entry.folder.name)
                        }
                    }
                    if !store.tags.isEmpty {
                        Divider().padding(.horizontal, 8).padding(.vertical, 2)
                        ForEach(store.sortedTags) { tag in
                            item(tag.name, symbol: "tag.fill", filter: .tag(tag.id), color: tag.color.color)
                        }
                    }
                }
                .padding(.vertical, 8)
            }
            Divider()
            item("Bin", symbol: "trash", filter: .bin, color: .secondary)
                .padding(.vertical, 6)
        }
        .frame(width: Self.width)
        .background(Theme.chrome)
        .contentShape(Rectangle())
        .contextMenu { NewItemHereMenuItems() }
    }

    /// One icon. Folders show their first letter so they can be told apart.
    private func item(_ name: String, symbol: String, filter: Filter, color: Color? = nil,
                      initial: String? = nil) -> some View {
        let selected = state.filter == filter
        return Button {
            state.filter = filter
            state.openNoteID = state.latestNote(in: filter, store: store)
        } label: {
            ZStack {
                Image(systemName: symbol)
                    .font(.system(size: 15))
                    .foregroundStyle(color ?? Theme.accent)
                if let letter = initial?.first {
                    Text(String(letter).uppercased())
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white)
                        .offset(y: 1)
                }
            }
            .frame(width: 32, height: 28)
            .background(selected ? Theme.selection : .clear, in: RoundedRectangle(cornerRadius: 7))

            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(name)
        .contextMenu {
            if filter != .bin {
                let target = store.defaults(for: filter)
                NewItemMenuItems(folderID: target.folderID, tagIDs: target.tagIDs, filter: filter)
            }
        }
    }
}

func indent(_ depth: Int) -> String {
    String(repeating: "\u{2003}", count: depth)
}

// MARK: - Menus for one item

/// "Move to folder" choices for a to-do or note, shown with a checkmark on the current one.
struct FolderMenuItems: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var state: AppState
    let ref: ItemRef

    var body: some View {
        let current = store.folderID(of: ref)
        Picker("Folder", selection: Binding(get: { current }, set: { store.setFolder(ref, to: $0) })) {
            Label(Store.inboxName, systemImage: "tray").tag(UUID?.none)
            ForEach(store.flattenedFolders(), id: \.folder.id) { entry in
                Text(indent(entry.depth) + entry.folder.name).tag(UUID?.some(entry.folder.id))
            }
        }
        .pickerStyle(.inline)
        .labelsHidden()
        Divider()
        Button("New Folder…") { state.editRequest = .newFolder(parentID: nil, moving: ref) }
    }
}

/// Label on/off choices for a to-do or note.
struct LabelMenuItems: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var state: AppState
    let ref: ItemRef

    var body: some View {
        let selected = store.tagIDs(of: ref)
        ForEach(store.sortedTags) { tag in
            Toggle(tag.name, isOn: Binding(
                get: { selected.contains(tag.id) },
                set: { _ in store.toggleTag(ref, tag.id) }
            ))
        }
        if !store.tags.isEmpty { Divider() }
        Button("New Label…") { state.editRequest = .newTag(applyTo: ref) }
    }
}

/// The folder and label submenus used in right-click menus.
struct OrganizeMenus: View {
    let ref: ItemRef

    var body: some View {
        Menu {
            FolderMenuItems(ref: ref)
        } label: {
            Label("Move to Folder", systemImage: "folder")
        }
        Menu {
            LabelMenuItems(ref: ref)
        } label: {
            Label("Labels", systemImage: "tag")
        }
    }
}

// MARK: - Small pieces

struct TagChip: View {
    let tag: Tag

    var body: some View {
        Text(tag.name)
            .font(.system(size: 10, weight: .medium))
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .foregroundStyle(tag.color.color)
            .background(tag.color.color.opacity(0.15), in: Capsule())
    }
}

struct TagChips: View {
    @EnvironmentObject var store: Store
    let ids: [UUID]

    var body: some View {
        let tags = store.tags(for: ids)
        if !tags.isEmpty {
            HStack(spacing: 4) {
                ForEach(tags) { TagChip(tag: $0) }
            }
        }
    }
}

struct SectionHeader<T: Identifiable>: View {
    let section: ItemSection<T>

    var body: some View {
        SectionLabel(title: section.title, symbol: section.symbol, color: section.color)
    }
}

// MARK: - Name sheet

struct EditSheet: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss

    let request: EditRequest

    @State private var name = ""
    @State private var color: TagColor = .blue
    @FocusState private var nameFocused: Bool

    private var isTag: Bool {
        switch request {
        case .newTag, .editTag: return true
        default: return false
        }
    }

    private var heading: String {
        switch request {
        case .newFolder(let parent, _):
            return parent.map { "New Folder in “\(store.folder($0)?.name ?? "")”" } ?? "New Folder"
        case .renameFolder: return "Rename Folder"
        case .newTag: return "New Label"
        case .editTag: return "Edit Label"
        }
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(heading).font(.headline)

            TextField(isTag ? "Label name" : "Folder name", text: $name)
                .textFieldStyle(.roundedBorder)
                .focused($nameFocused)
                .onSubmit(save)

            if isTag {
                HStack(spacing: 8) {
                    ForEach(TagColor.allCases, id: \.self) { option in
                        Circle()
                            .fill(option.color)
                            .frame(width: 18, height: 18)
                            .overlay(
                                Circle().strokeBorder(Color.primary.opacity(option == color ? 0.8 : 0), lineWidth: 2)
                                    .padding(-3)
                            )
                            .onTapGesture { color = option }
                            .help(option.rawValue.capitalized)
                    }
                }
                .padding(.leading, 3)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(trimmed.isEmpty)
            }
        }
        .padding(18)
        .frame(width: 300)
        .onAppear {
            switch request {
            case .renameFolder(let id): name = store.folder(id)?.name ?? ""
            case .editTag(let id):
                name = store.tag(id)?.name ?? ""
                color = store.tag(id)?.color ?? .blue
            case .newTag:
                // Pick a color not used yet, so new labels look different.
                let used = Set(store.tags.map(\.color))
                color = TagColor.allCases.first { !used.contains($0) } ?? .blue
            default: break
            }
            DispatchQueue.main.async { nameFocused = true }
        }
    }

    private func save() {
        guard !trimmed.isEmpty else { return }
        switch request {
        case .newFolder(let parent, let moving):
            let id = store.addFolder(trimmed, parentID: parent)
            if let moving {
                store.setFolder(moving, to: id)
            } else {
                state.filter = .folder(id)
            }
        case .renameFolder(let id):
            store.renameFolder(id, to: trimmed)
        case .newTag(let applyTo):
            let id = store.addTag(trimmed, color: color)
            if let applyTo { store.toggleTag(applyTo, id) }
        case .editTag(let id):
            store.updateTag(id, name: trimmed, color: color)
        }
        dismiss()
    }
}

// MARK: - Resizing

/// A resize bar between two columns, in the style of VS Code's sashes: at rest it's just a
/// hairline; hover it and the left-right cursor shows at once, and after a short pause the bar
/// lights up in the accent colour (straight away while dragging). It takes its own few points of
/// space rather than overlapping the columns, because a text editor under the pointer keeps
/// resetting the cursor to the I-beam.
/// Drag to resize; double-click for the standard width. Optionally collapses when dragged very narrow.
struct ResizeHandle: View {
    @Binding var width: CGFloat
    let range: ClosedRange<CGFloat>
    let standardWidth: CGFloat
    var collapseBelow: CGFloat? = nil
    var onCollapse: (() -> Void)? = nil
    var help = "Drag to resize. Double-click for the standard width."

    /// How wide the bar is. All of it is the grab area.
    static let gutterWidth: CGFloat = 6
    /// How long the pointer rests on the bar before it lights up (VS Code uses 300 ms).
    static let hoverDelay: TimeInterval = 0.3

    @State private var startWidth: CGFloat?
    @State private var hovering = false
    @State private var highlighted = false
    @State private var hoverWork: DispatchWorkItem?

    private var lit: Bool { highlighted || startWidth != nil }

    var body: some View {
        ZStack {
            Rectangle().fill(Theme.hairline).frame(width: 1)
            Rectangle()
                .fill(Theme.gradientDown)
                .opacity(lit ? 1 : 0)
                .animation(.easeOut(duration: 0.1), value: lit)
            ResizeGrabArea(
                help: help,
                onHover: hoverChanged,
                onDrag: dragChanged,
                onDragEnd: { startWidth = nil },
                onDoubleClick: {
                    withAnimation(.easeInOut(duration: 0.15)) { width = clamp(standardWidth) }
                }
            )
        }
        .frame(width: Self.gutterWidth)
        .onDisappear {
            hoverWork?.cancel()
            hovering = false
            highlighted = false
            startWidth = nil
        }
    }

    private func hoverChanged(_ inside: Bool) {
        hovering = inside
        hoverWork?.cancel()
        if inside {
            let work = DispatchWorkItem { if hovering { highlighted = true } }
            hoverWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.hoverDelay, execute: work)
        } else {
            highlighted = false
        }
    }

    /// Returns false when the drag collapsed the column, which ends the drag.
    private func dragChanged(_ translation: CGFloat) -> Bool {
        let start = startWidth ?? width
        startWidth = start
        let proposed = start + translation
        if let collapseBelow, proposed < collapseBelow, let onCollapse {
            startWidth = nil
            onCollapse()
            return false
        }
        width = clamp(proposed)
        return true
    }

    private func clamp(_ value: CGFloat) -> CGFloat {
        min(max(value, range.lowerBound), range.upperBound)
    }
}

/// The grab area of a ResizeHandle, done in AppKit so it owns the cursor: it shows the
/// left-right resize arrows on hover and through the whole drag, even over a text editor.
private struct ResizeGrabArea: NSViewRepresentable {
    let help: String
    let onHover: (Bool) -> Void
    let onDrag: (CGFloat) -> Bool
    let onDragEnd: () -> Void
    let onDoubleClick: () -> Void

    func makeNSView(context: Context) -> GrabView {
        let view = GrabView()
        update(view)
        return view
    }

    func updateNSView(_ view: GrabView, context: Context) { update(view) }

    private func update(_ view: GrabView) {
        view.toolTip = help
        view.onHover = onHover
        view.onDrag = onDrag
        view.onDragEnd = onDragEnd
        view.onDoubleClick = onDoubleClick
    }

    final class GrabView: NSView {
        var onHover: (Bool) -> Void = { _ in }
        var onDrag: (CGFloat) -> Bool = { _ in true }
        var onDragEnd: () -> Void = {}
        var onDoubleClick: () -> Void = {}

        private var dragStartX: CGFloat?
        private var trackingArea: NSTrackingArea?

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let trackingArea { removeTrackingArea(trackingArea) }
            let area = NSTrackingArea(rect: .zero,
                                      options: [.mouseEnteredAndExited, .cursorUpdate, .activeInKeyWindow, .inVisibleRect],
                                      owner: self, userInfo: nil)
            addTrackingArea(area)
            trackingArea = area
        }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .resizeLeftRight)
        }

        override func cursorUpdate(with event: NSEvent) {
            NSCursor.resizeLeftRight.set()
        }

        override func mouseEntered(with event: NSEvent) {
            NSCursor.resizeLeftRight.set()
            onHover(true)
        }

        override func mouseExited(with event: NSEvent) {
            onHover(false)
        }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 {
                dragStartX = nil
                onDoubleClick()
                return
            }
            dragStartX = event.locationInWindow.x
            NSCursor.resizeLeftRight.set()
        }

        override func mouseDragged(with event: NSEvent) {
            guard let start = dragStartX else { return }
            NSCursor.resizeLeftRight.set()
            if !onDrag(event.locationInWindow.x - start) {
                dragStartX = nil
            }
        }

        override func mouseUp(with event: NSEvent) {
            if dragStartX != nil {
                dragStartX = nil
                onDragEnd()
            }
            // The pointer may have left the handle during the drag.
            if let window, !bounds.contains(convert(event.locationInWindow, from: nil)) {
                onHover(false)
                window.invalidateCursorRects(for: self)
            }
        }
    }
}

// MARK: - Sidebar selection

extension AppState {
    /// What's highlighted in the sidebar: the open note if there is one, otherwise the folder or label.
    var sidebarSelection: SidebarSelection { openNoteID.map(SidebarSelection.note) ?? .filter(filter) }

    func select(_ selection: SidebarSelection, store: Store) {
        switch selection {
        case .filter(let filter):
            self.filter = filter
            openNoteID = latestNote(in: filter, store: store)
        case .note(let id):
            reveal(folderID: store.notes.first { $0.id == id }?.folderID, store: store)
            openNoteID = id
        case .todo(let id):
            reveal(folderID: store.todos.first { $0.id == id }?.folderID, store: store)
            openNoteID = nil
            revealTodoID = id
        }
    }

    /// Clicking a folder (or the Inbox) opens its most recently edited note, including notes in its
    /// subfolders. Not on a board, when only to-dos are shown, or for All and labels.
    func latestNote(in filter: Filter, store: Store) -> UUID? {
        switch filter {
        case .folder, .unfiled: break
        default: return nil
        }
        guard !isBoard(filter), kindFilter != .todos else { return nil }
        return store.entries(for: filter, showing: .notes, search: "")
            .compactMap(\.note)
            .max { $0.updatedAt < $1.updatedAt }?.id
    }

    /// Switch to the item's folder unless the current view already shows it.
    private func reveal(folderID: UUID?, store: Store) {
        let inView: Bool
        switch filter {
        case .all: inView = true
        case .unfiled: inView = folderID == nil
        case .folder(let id): inView = folderID.map { store.folderAndDescendants(id).contains($0) } ?? false
        case .tag, .bin: inView = false
        }
        if !inView { filter = folderID.map(Filter.folder) ?? .unfiled }
        if kindFilter != .all { kindFilter = .all }
        search = ""
    }
}

/// A clickable sidebar row. Selected: an accent-tinted pill.
/// Hovered: a faint raised fill. (Doris draws its own selection instead of the system's blue one.)
struct SidebarRowStyle: ViewModifier {
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(selected ? Theme.selection : hovering ? Theme.raised.opacity(0.7) : .clear)
            )
            .padding(.horizontal, -6)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .onTapGesture(perform: action)
    }
}

// MARK: - Files in the sidebar

/// Reorders notes in the sidebar as one is dragged over the others. The drag carries plain text,
/// "doris-note:<id>"; the note editor ignores that text, so a stray drop doesn't paste it anywhere.
struct NoteReorderDrop: DropDelegate {
    static let prefix = "doris-note:"
    let target: UUID
    /// The sidebar only reorders within a folder; the middle list reorders across what it shows.
    var sameFolderOnly = true
    let store: Store
    let state: AppState

    /// Only notes dragged from the sidebar, not text from elsewhere.
    func validateDrop(info: DropInfo) -> Bool {
        state.draggingNoteID != nil && info.hasItemsConforming(to: [.text])
    }

    func dropEntered(info: DropInfo) {
        guard let dragged = state.draggingNoteID, dragged != target else { return }
        withAnimation(.easeInOut(duration: 0.15)) {
            store.moveNote(dragged, to: target, sameFolderOnly: sameFolderOnly)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        state.draggingNoteID = nil
        return true
    }

    func dropExited(info: DropInfo) {}
}

// MARK: - Dragging folders

enum FolderDropZone { case before, inside, after }

/// Shows where a dragged folder or note will land on a folder row: a line above or below it
/// (alongside that folder), or the whole row lit up (inside it).
struct FolderDropTarget: ViewModifier {
    let folderID: UUID?   // nil = the Inbox
    @EnvironmentObject var store: Store
    @EnvironmentObject var state: AppState
    @State private var zone: FolderDropZone?
    @State private var height: CGFloat = 24

    func body(content: Content) -> some View {
        content
            .background(GeometryReader { geometry in
                Color.clear
                    .onAppear { height = geometry.size.height }
                    .onChange(of: geometry.size.height) { height = $0 }
            })
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(Theme.accent.opacity(0.16))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.accent, lineWidth: 1.5))
                    .padding(.horizontal, -6)
                    .opacity(zone == .inside ? 1 : 0)
            )
            .overlay(alignment: .top) { insertionLine.opacity(zone == .before ? 1 : 0).offset(y: -2) }
            .overlay(alignment: .bottom) { insertionLine.opacity(zone == .after ? 1 : 0).offset(y: 2) }
            .onDrop(of: [.text], delegate: FolderDrop(folderID: folderID, height: height,
                                                      store: store, state: state, zone: $zone))
    }

    private var insertionLine: some View {
        Capsule()
            .fill(Theme.gradient)
            .frame(height: 2.5)
            .allowsHitTesting(false)
    }
}

/// Drops onto a folder row. The drag carries plain text ("doris-folder:<id>" or "doris-note:<id>"),
/// which the note editor ignores.
struct FolderDrop: DropDelegate {
    static let prefix = "doris-folder:"
    let folderID: UUID?
    let height: CGFloat
    let store: Store
    let state: AppState
    @Binding var zone: FolderDropZone?

    func validateDrop(info: DropInfo) -> Bool {
        (state.draggingFolderID != nil || state.draggingNoteID != nil) && info.hasItemsConforming(to: [.text])
    }

    /// Top quarter: above this folder. Bottom quarter: below it. Middle: inside it.
    /// The Inbox only takes things inside it (a folder dropped there goes to the top level).
    private func zone(for info: DropInfo) -> FolderDropZone? {
        if state.draggingNoteID != nil { return .inside }
        guard let dragged = state.draggingFolderID, dragged != folderID else { return nil }
        guard let folderID else {
            return store.folder(dragged)?.parentID == nil ? nil : .inside
        }
        let y = info.location.y
        let proposed: FolderDropZone = y < height * 0.28 ? .before : y > height * 0.72 ? .after : .inside
        switch proposed {
        case .inside:
            return store.canMoveFolder(dragged, into: folderID) ? .inside : nil
        case .before, .after:
            let parent = store.folder(folderID)?.parentID
            return store.canMoveFolder(dragged, into: parent) ? proposed : nil
        }
    }

    func dropEntered(info: DropInfo) { zone = zone(for: info) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        let new = zone(for: info)
        if new != zone { zone = new }
        return DropProposal(operation: new == nil ? .forbidden : .move)
    }

    func dropExited(info: DropInfo) { zone = nil }

    func performDrop(info: DropInfo) -> Bool {
        let landing = zone(for: info)
        zone = nil
        defer {
            state.draggingFolderID = nil
            state.draggingNoteID = nil
        }
        guard let landing else { return false }
        withAnimation(.easeInOut(duration: 0.15)) {
            if let note = state.draggingNoteID {
                store.moveNote(note, intoFolder: folderID)
            } else if let dragged = state.draggingFolderID {
                switch landing {
                case .inside: store.moveFolder(dragged, into: folderID)
                case .before, .after:
                    if let folderID { store.placeFolder(dragged, beside: folderID, after: landing == .after) }
                }
            }
            // Open the folder so what was dropped into it can be seen.
            if landing == .inside { state.isExpanded(folderID ?? AppState.inboxKey).wrappedValue = true }
        }
        return true
    }
}

enum SidebarSelection: Hashable {
    case filter(Filter)
    case note(UUID)
    case todo(UUID)
}

/// A to-do or note listed under its folder in the sidebar.
struct SidebarFileRow: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var state: AppState
    let entry: Entry
    @State private var hoveringNote: UUID?

    var body: some View {
        switch entry {
        case .todo(let todo):
            HStack(spacing: 5) {
                Button {
                    withAnimation { store.toggle(todo.id) }
                } label: {
                    AccentCheckbox(done: false, size: 11)
                        .frame(width: 14)
                }
                .buttonStyle(.plain)
                .help("Mark as done")
                Text(todo.title.isEmpty ? "New to-do" : todo.title)
                    .font(.system(size: 12))
                    .lineLimit(1)
                    .foregroundStyle(todo.title.isEmpty ? .tertiary : .primary)
            }
            .modifier(SidebarRowStyle(selected: false) { state.select(.todo(todo.id), store: store) })
            .contextMenu { TodoMenuItems(todo: todo) }
            .help(todo.title)

        case .note(let note):
            HStack(spacing: 5) {
                Image(systemName: "note.text")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.note)
                    .frame(width: 14)
                Text(note.title)
                    .font(.system(size: 12))
                    .lineLimit(1)
                Spacer(minLength: 2)
                // Quick delete: straight to the Bin, no question asked (it can be restored from there).
                Button {
                    if state.openNoteID == note.id { state.openNoteID = nil }
                    withAnimation { store.binNote(note.id) }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 16, height: 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .opacity(hoveringNote == note.id ? 1 : 0)
                .help("Move to Bin")
            }
            .onHover { hoveringNote = $0 ? note.id : (hoveringNote == note.id ? nil : hoveringNote) }
            // Drag a note onto another in the same folder to reorder; the others move aside as you go.
            .onDrag {
                state.draggingFolderID = nil
                state.draggingNoteID = note.id
                return NSItemProvider(object: (NoteReorderDrop.prefix + note.id.uuidString) as NSString)
            }
            .onDrop(of: [.text], delegate: NoteReorderDrop(target: note.id, store: store, state: state))
            .modifier(SidebarRowStyle(selected: state.sidebarSelection == .note(note.id)) {
                state.select(.note(note.id), store: store)
            })
            .contextMenu { NoteMenuItems(note: note) }
            .help(note.title)
        }
    }
}
