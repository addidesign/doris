import SwiftUI
import UniformTypeIdentifiers

extension TodoStage {
    var color: Color {
        switch self {
        case .backlog: return .secondary
        case .blocked: return .red
        case .inProgress: return Theme.accent
        case .testing: return .orange
        case .complete: return .green
        }
    }
}

/// The to-dos of the selected folder or label (or everything, under All) as a board with
/// five columns. Drag cards between columns and up and down; double-click a card to edit it.
struct KanbanBoardView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var state: AppState

    static let minColumnWidth: CGFloat = 170
    static let spacing: CGFloat = 12

    var body: some View {
        let query = state.search.trimmingCharacters(in: .whitespaces)
        let todos = store.filtered(store.todos, by: state.filter)
            .filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }
        // Show each card's folder unless every card is in the folder being shown.
        let showFolder: Bool = {
            if case .folder(let id) = state.filter { return todos.contains { $0.folderID != id } }
            return true
        }()

        GeometryReader { geo in
            let columns = CGFloat(TodoStage.allCases.count)
            let width = max(Self.minColumnWidth, (geo.size.width - Self.spacing * (columns + 1)) / columns)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: Self.spacing) {
                    ForEach(TodoStage.allCases) { stage in
                        KanbanColumn(stage: stage, cards: todos.filter { $0.stage == stage }, showFolder: showFolder)
                            .frame(width: width)
                    }
                }
                .padding(Self.spacing)
                .frame(minHeight: geo.size.height, alignment: .top)
            }
        }
        .background(Theme.list)
        // The board has no text field of its own; don't let the search box take the cursor.
        .onAppear {
            DispatchQueue.main.async {
                (NSApp.delegate as? AppDelegate)?.releaseSearchFocusOnBoard()
            }
        }
    }
}

struct KanbanColumn: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var state: AppState
    let stage: TodoStage
    let cards: [TodoItem]
    let showFolder: Bool

    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Circle().fill(stage.color).frame(width: 7, height: 7)
                SectionLabel(title: stage.title)
                Spacer()
                Text("\(cards.count)")
                    .font(.system(size: 10, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Theme.raised, in: Capsule())
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .padding(.bottom, 8)

            ScrollView(.vertical) {
                LazyVStack(spacing: 8) {
                    ForEach(cards) { todo in
                        KanbanCard(todo: todo, showFolder: showFolder)
                    }
                    AddCardButton(stage: stage)
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 10)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.chrome, in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(targeted ? AnyShapeStyle(stage.color.opacity(0.8)) : AnyShapeStyle(Theme.hairline),
                              lineWidth: targeted ? 1.5 : 1)
        )
        // Dropping on the column (not on a card) puts the card at the end of it.
        .onDrop(of: [.text], delegate: KanbanColumnDrop(stage: stage, store: store, state: state, targeted: $targeted))
    }
}

struct KanbanCard: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var state: AppState
    let todo: TodoItem
    let showFolder: Bool

    @State private var hovering = false
    @State private var editing = false
    @FocusState private var fieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                Button {
                    withAnimation { store.toggle(todo.id) }
                } label: {
                    AccentCheckbox(done: todo.done, size: 15)
                }
                .buttonStyle(.plain)
                .padding(.top, 1)
                .help(todo.done ? "Mark as not done" : "Mark as done")

                if editing {
                    TextField("New card", text: store.titleBinding(todo.id), axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .focused($fieldFocused)
                        .onSubmit { fieldFocused = false }
                } else {
                    Text(todo.title.isEmpty ? "New card" : todo.title)
                        .font(.system(size: 13))
                        .foregroundStyle(todo.title.isEmpty ? .tertiary : (todo.done ? .secondary : .primary))
                        .strikethrough(todo.done)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Button {
                    state.pendingDelete = .toBin(.todo(todo.id))
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 14, height: 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .opacity(hovering ? 1 : 0)
                .help("Move to Bin")
            }

            if showFolder && todo.folderID != nil || !todo.tagIDs.isEmpty {
                HStack(spacing: 6) {
                    if showFolder && todo.folderID != nil {
                        Label(store.folderPath(todo.folderID), systemImage: "folder")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    TagChips(ids: todo.tagIDs)
                }
                .padding(.leading, 23)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(hovering ? Theme.raisedHover : Theme.raised, in: RoundedRectangle(cornerRadius: 9))
        .overlay(alignment: .leading) {
            // A thin bar in the column's colour.
            Capsule().fill(todo.stage.color.opacity(0.9)).frame(width: 3).padding(.vertical, 9).offset(x: 2)
        }
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.hairline))
        .contentShape(RoundedRectangle(cornerRadius: 9))
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { startEditing() }
        .onDrag {
            state.draggingTodoID = todo.id
            return NSItemProvider(object: (KanbanCardDrop.prefix + todo.id.uuidString) as NSString)
        }
        .onDrop(of: [.text], delegate: KanbanCardDrop(target: todo, store: store, state: state))
        .contextMenu {
            Menu("Move To") {
                ForEach(TodoStage.allCases) { stage in
                    Button(todo.stage == stage ? "✓ \(stage.title)" : stage.title) {
                        withAnimation { store.moveTodo(todo.id, to: stage) }
                    }
                }
            }
            Button("Edit") { startEditing() }
            Divider()
            TodoMenuItems(todo: todo)
        }
        .onAppear(perform: takeFocusIfAsked)
        .onChange(of: state.editingTodoID) { _ in takeFocusIfAsked() }
        .onChange(of: fieldFocused) { focused in
            guard !focused else { return }
            editing = false
            if state.editingTodoID == todo.id { state.editingTodoID = nil }
            store.removeTodoIfEmpty(todo.id)
        }
    }

    private func startEditing() {
        editing = true
        DispatchQueue.main.async { fieldFocused = true }
    }

    /// A card just added with "+ Add card" starts in edit mode.
    private func takeFocusIfAsked() {
        guard state.editingTodoID == todo.id else { return }
        startEditing()
    }
}

/// "+ Add card" at the foot of a column: a new card there, in the folder or label being shown.
struct AddCardButton: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var state: AppState
    let stage: TodoStage
    @State private var hovering = false

    var body: some View {
        Button {
            let target = store.defaults(for: state.filter)
            let id = store.insertTodo(after: nil, folderID: target.folderID, tagIDs: target.tagIDs)
            store.moveTodo(id, to: stage)
            state.editingTodoID = id
        } label: {
            Label("Add card", systemImage: "plus")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(hovering ? Theme.accent : .secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(hovering ? Theme.raised.opacity(0.6) : .clear, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Add a card to \(stage.title)")
    }
}

// MARK: - Dragging cards

/// Dragging a card over another moves it into that card's place (and column) as you go.
/// The drag carries "doris-todo:<id>" as text, which the note editor ignores.
struct KanbanCardDrop: DropDelegate {
    static let prefix = "doris-todo:"
    let target: TodoItem
    let store: Store
    let state: AppState

    func validateDrop(info: DropInfo) -> Bool { state.draggingTodoID != nil }

    func dropEntered(info: DropInfo) {
        guard let dragged = state.draggingTodoID, dragged != target.id else { return }
        withAnimation(.easeInOut(duration: 0.15)) { store.moveTodo(dragged, to: target.stage, before: target.id) }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        state.draggingTodoID = nil
        return true
    }
}

/// Dropping on a column's empty space moves the card to the end of that column.
struct KanbanColumnDrop: DropDelegate {
    let stage: TodoStage
    let store: Store
    let state: AppState
    @Binding var targeted: Bool

    func validateDrop(info: DropInfo) -> Bool { state.draggingTodoID != nil }

    func dropEntered(info: DropInfo) {
        targeted = true
        guard let dragged = state.draggingTodoID,
              store.todos.first(where: { $0.id == dragged })?.stage != stage else { return }
        withAnimation(.easeInOut(duration: 0.15)) { store.moveTodo(dragged, to: stage) }
    }

    func dropExited(info: DropInfo) { targeted = false }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        targeted = false
        state.draggingTodoID = nil
        return true
    }
}

// MARK: - List / Board switch

/// Two small buttons in the header: show the selected folder or label as a list or as a board.
struct ViewModeToggle: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        let board = state.isBoard(state.filter)
        HStack(spacing: 2) {
            button("list.bullet", selected: !board, help: "Show as a list (⌥⌘1)") { state.setBoard(false, for: state.filter) }
            button("rectangle.split.3x1", selected: board, help: "Show as a board (⌥⌘2)") { state.setBoard(true, for: state.filter) }
        }
        .padding(2)
        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.hairline))
    }

    private func button(_ symbol: String, selected: Bool, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(selected ? Theme.accent : .secondary)
                .frame(width: 24, height: 18)
                .background(selected ? Theme.selection : .clear, in: RoundedRectangle(cornerRadius: 5))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

/// A small label for to-dos on their way (Blocked, In Progress, Testing), shown in the list view.
struct StageChip: View {
    let stage: TodoStage

    var body: some View {
        Label(stage.title, systemImage: stage.symbol)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(stage.color)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(stage.color.opacity(0.15), in: Capsule())
    }
}
