import SwiftUI

/// Deleted to-dos and notes. Restore them, or delete them forever.
struct BinView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var state: AppState

    private struct Row: Identifiable {
        let ref: ItemRef
        let title: String
        let detail: String
        let isNote: Bool
        let folderID: UUID?
        let deletedAt: Date
        var id: ItemRef { ref }
    }

    private var rows: [Row] {
        let query = state.search.trimmingCharacters(in: .whitespaces)
        let todos = store.binTodos.map {
            Row(ref: .todo($0.item.id), title: $0.item.title, detail: $0.item.done ? "Completed to-do" : "To-do",
                isNote: false, folderID: $0.item.folderID, deletedAt: $0.deletedAt)
        }
        let notes = store.binNotes.map {
            Row(ref: .note($0.item.id), title: $0.item.title, detail: $0.item.preview,
                isNote: true, folderID: $0.item.folderID, deletedAt: $0.deletedAt)
        }
        return (todos + notes)
            .filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) || $0.detail.localizedCaseInsensitiveContains(query) }
            .sorted { $0.deletedAt > $1.deletedAt }
    }

    var body: some View {
        let rows = rows
        VStack(spacing: 0) {
            HStack {
                Text("Deleted items stay here until you delete them forever.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Empty Bin…") { state.pendingDelete = .emptyBin(count: store.binCount) }
                    .controlSize(.small)
                    .disabled(store.binCount == 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider()

            if rows.isEmpty {
                EmptyState(symbol: "trash", title: store.binCount == 0 ? "The Bin is empty" : "No matches",
                           subtitle: store.binCount == 0 ? "Deleted to-dos and notes show up here." : "Try other words.")
            } else {
                List(rows) { row in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: row.isNote ? "note.text" : "checklist")
                            .foregroundStyle(row.isNote ? Theme.note : .secondary)
                            .frame(width: 16)
                            .padding(.top, 1)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.title).lineLimit(1)
                            Text("Deleted \(row.deletedAt.formatted(.relative(presentation: .named))) · from \(store.folderPath(row.folderID))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Button {
                            withAnimation { store.restore(row.ref) }
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                        }
                        .buttonStyle(.borderless)
                        .help("Restore")

                        Button {
                            state.pendingDelete = .forever(row.ref)
                        } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(.red)
                        }
                        .buttonStyle(.borderless)
                        .help("Delete forever")
                    }
                    .padding(.vertical, 3)
                    .contextMenu {
                        Button("Restore") { withAnimation { store.restore(row.ref) } }
                        Divider()
                        Button("Delete Forever…", role: .destructive) { state.pendingDelete = .forever(row.ref) }
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
            }

            Divider()
            Text(store.binCount == 1 ? "1 item in the Bin" : "\(store.binCount) items in the Bin")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
        }
        .background(Theme.list)
    }
}

/// Confirmation alerts for every kind of delete.
struct DeleteConfirmation: ViewModifier {
    @EnvironmentObject var store: Store
    @EnvironmentObject var state: AppState

    func body(content: Content) -> some View {
        content.alert(title, isPresented: isPresented, presenting: state.pendingDelete) { request in
            Button(confirmLabel(request), role: .destructive) { perform(request) }
            Button("Cancel", role: .cancel) {}
        } message: { request in
            Text(message(request))
        }
    }

    private var isPresented: Binding<Bool> {
        Binding(get: { state.pendingDelete != nil }, set: { if !$0 { state.pendingDelete = nil } })
    }

    private var title: String {
        switch state.pendingDelete {
        case .toBin(let ref)?: return "Move “\(store.displayName(ref))” to the Bin?"
        case .completedToBin(_, let count)?:
            return count == 1 ? "Move 1 completed to-do to the Bin?" : "Move \(count) completed to-dos to the Bin?"
        case .forever(let ref)?: return "Delete “\(store.displayName(ref))” forever?"
        case .emptyBin(let count)?: return count == 1 ? "Delete 1 item forever?" : "Delete \(count) items forever?"
        case nil: return ""
        }
    }

    private func message(_ request: DeleteRequest) -> String {
        switch request {
        case .toBin, .completedToBin: return "You can restore it from the Bin later."
        case .forever: return "It will be gone for good. This can't be undone."
        case .emptyBin: return "Everything in the Bin will be gone for good. This can't be undone."
        }
    }

    private func confirmLabel(_ request: DeleteRequest) -> String {
        switch request {
        case .toBin, .completedToBin: return "Move to Bin"
        case .forever: return "Delete Forever"
        case .emptyBin: return "Empty Bin"
        }
    }

    private func perform(_ request: DeleteRequest) {
        withAnimation {
            switch request {
            case .toBin(let ref):
                if case .note(let id) = ref, state.openNoteID == id { state.openNoteID = nil }
                store.bin(ref)
            case .completedToBin(let filter, _):
                store.binCompleted(in: filter)
            case .forever(let ref):
                store.deleteForever(ref)
            case .emptyBin:
                store.emptyBin()
            }
        }
        state.pendingDelete = nil
    }
}
