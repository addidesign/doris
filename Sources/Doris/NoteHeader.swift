import SwiftUI

/// The top of an open note: a large title field, then its labels with a button to add or create one.
/// A note doesn't need a title; without one, it's named after the first 15 characters of its text,
/// and the field shows that name faintly.
struct NoteHeader: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var state: AppState
    let noteID: UUID
    /// Put the cursor in the title when the header appears (a new note).
    let focusTitle: Bool

    @FocusState private var titleFocused: Bool
    @State private var pickingLabels = false

    private var note: Note? { store.notes.first { $0.id == noteID } }

    var body: some View {
        let tags = store.tags(for: note?.tagIDs ?? [])
        VStack(alignment: .leading, spacing: 10) {
            TextField("Title", text: store.noteTitleBinding(noteID), prompt: Text(placeholder), axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .lineLimit(1...3)
                .focused($titleFocused)
                .onSubmit { state.focusNoteBody += 1 }
                .help("The note's title. Leave it empty to name the note after its first line.")

            HStack(spacing: 6) {
                ForEach(tags) { tag in
                    RemovableTagChip(tag: tag) {
                        store.toggleTag(.note(noteID), tag.id)
                    }
                }
                Button {
                    pickingLabels = true
                } label: {
                    Label(tags.isEmpty ? "Add label" : "Label", systemImage: "plus")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Theme.raised, in: Capsule())
                        .overlay(Capsule().strokeBorder(Theme.hairline))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Add a label, or create a new one")
                .popover(isPresented: $pickingLabels, arrowEdge: .bottom) {
                    LabelPicker(noteID: noteID)
                }
            }
        }
        // Line up with the note's text (the text view's inset plus its line padding).
        .padding(.leading, NoteTextView.inset.width + 5)
        .padding(.trailing, NoteTextView.inset.width)
        .padding(.top, 16)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            if focusTitle { DispatchQueue.main.async { titleFocused = true } }
        }
    }

    /// What the empty title field shows: the name the note gets from its text, or just "Title".
    private var placeholder: String {
        guard let note, !note.hasOwnTitle, note.firstLine != nil else { return "Title" }
        return note.title
    }
}

/// A label on the note, with an × to take it off.
struct RemovableTagChip: View {
    let tag: Tag
    let remove: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(tag.color.color).frame(width: 6, height: 6)
            Text(tag.name)
                .lineLimit(1)
            Button(action: remove) {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
            }
            .buttonStyle(.plain)
            .opacity(hovering ? 1 : 0.45)
            .help("Remove the label \(tag.name)")
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(tag.color.color)
        .padding(.leading, 7)
        .padding(.trailing, 6)
        .padding(.vertical, 3)
        .background(tag.color.color.opacity(0.15), in: Capsule())
        .onHover { hovering = $0 }
    }
}

/// Pick labels for a note, or type a new name to create one.
struct LabelPicker: View {
    @EnvironmentObject var store: Store
    let noteID: UUID

    @State private var query = ""
    @FocusState private var searchFocused: Bool

    private var trimmed: String { query.trimmingCharacters(in: .whitespaces) }
    private var noteTags: [UUID] { store.notes.first { $0.id == noteID }?.tagIDs ?? [] }
    private var matches: [Tag] {
        trimmed.isEmpty ? store.sortedTags : store.sortedTags.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
    }
    private var exactMatch: Tag? {
        store.tags.first { $0.name.compare(trimmed, options: .caseInsensitive) == .orderedSame }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(store.tags.isEmpty ? "Name a new label" : "Find or create a label", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .modifier(ThemedFieldBackground(focused: searchFocused, cornerRadius: 7))
                .focused($searchFocused)
                .onSubmit(submit)

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(matches) { tag in
                        LabelPickerRow(tag: tag, on: noteTags.contains(tag.id)) {
                            store.toggleTag(.note(noteID), tag.id)
                        }
                    }
                    if !trimmed.isEmpty && exactMatch == nil {
                        Button(action: create) {
                            Label("Create label “\(trimmed)”", systemImage: "plus.circle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.accent)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 5)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if matches.isEmpty && trimmed.isEmpty {
                        Text("No labels yet. Type a name to create one.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(6)
                    }
                }
            }
            .frame(maxHeight: 240)
        }
        .padding(10)
        .frame(width: 250)
        .fontDesign(.rounded)
        .onAppear { DispatchQueue.main.async { searchFocused = true } }
    }

    /// Return: tick the label with that name, or create it.
    private func submit() {
        guard !trimmed.isEmpty else { return }
        if let tag = exactMatch {
            if !noteTags.contains(tag.id) { store.toggleTag(.note(noteID), tag.id) }
            query = ""
        } else {
            create()
        }
    }

    private func create() {
        guard !trimmed.isEmpty else { return }
        // New labels take the next colour round, so they're easy to tell apart.
        let colors = TagColor.allCases.filter { $0 != .gray }
        let id = store.addTag(trimmed, color: colors[store.tags.count % colors.count])
        store.toggleTag(.note(noteID), id)
        query = ""
    }
}

private struct LabelPickerRow: View {
    let tag: Tag
    let on: Bool
    let toggle: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                Circle().fill(tag.color.color).frame(width: 8, height: 8)
                Text(tag.name).font(.system(size: 13)).lineLimit(1)
                Spacer(minLength: 0)
                if on {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.accent)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .background(hovering ? Theme.raisedHover : .clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
