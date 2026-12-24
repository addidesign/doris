import SwiftUI

// MARK: - Conversation

/// One message in a note's chat. The assistant's raw reply can carry a whole new version of the
/// note between <updated_note> tags; the panel shows that as a change to apply, not as text.
struct ChatMessage: Identifiable {
    let id = UUID()
    let role: ChatTurn.Role
    var text: String
    /// The note's text before this message's change was applied, so it can be undone.
    var replacedBody: String?

    private static let open = "<updated_note>"
    private static let close = "</updated_note>"

    /// What to show in the bubble: the reply without the new note.
    var visibleText: String {
        guard let start = text.range(of: Self.open) else { return text }
        var shown = String(text[..<start.lowerBound])
        if let end = text.range(of: Self.close, range: start.upperBound..<text.endIndex) {
            shown += text[end.upperBound...]
        }
        return shown.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The new note text, once it has been written out in full.
    var proposal: String? {
        guard let start = text.range(of: Self.open),
              let end = text.range(of: Self.close, range: start.upperBound..<text.endIndex) else { return nil }
        var body = String(text[start.upperBound..<end.lowerBound])
        if body.hasPrefix("\n") { body.removeFirst() }
        if body.hasSuffix("\n") { body.removeLast() }
        return body
    }

    /// True while the new note is still being written.
    var isWritingProposal: Bool { text.contains(Self.open) && proposal == nil }
}

/// A note's chat with the connected model. Kept while Doris runs (not saved to disk).
@MainActor
final class NoteChat: ObservableObject {
    let noteID: UUID
    @Published var messages: [ChatMessage] = []
    @Published var input = ""
    @Published private(set) var isReplying = false
    @Published var error: String?
    private var task: Task<Void, Never>?

    init(noteID: UUID) { self.noteID = noteID }

    func send(_ text: String, store: Store) {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isReplying else { return }
        guard let provider = AIProvider.selected else {
            error = "Choose Claude or ChatGPT in Settings → AI."
            return
        }
        let key = AIKeys.shared.key(for: provider)
        guard !key.isEmpty else {
            error = AIError.noKey(provider).errorDescription
            return
        }
        guard let note = store.notes.first(where: { $0.id == noteID }) else { return }

        error = nil
        input = ""
        messages.append(ChatMessage(role: .user, text: question))
        let turns = messages.map { ChatTurn(role: $0.role, text: $0.text) }
        messages.append(ChatMessage(role: .assistant, text: ""))
        let replyID = messages[messages.count - 1].id
        isReplying = true

        let system = Self.instructions(note: note, folder: store.folderPath(note.folderID))
        let stream = AIClient.stream(provider: provider, model: provider.model, key: key, system: system, turns: turns)
        task = Task { [weak self] in
            do {
                for try await chunk in stream {
                    guard let self, let i = self.messages.firstIndex(where: { $0.id == replyID }) else { return }
                    self.messages[i].text += chunk
                }
            } catch is CancellationError {
            } catch {
                self?.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            guard let self else { return }
            // Drop an empty reply (stopped or failed before any text).
            if let i = self.messages.firstIndex(where: { $0.id == replyID }), self.messages[i].text.isEmpty {
                self.messages.remove(at: i)
            }
            self.isReplying = false
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        isReplying = false
    }

    func clear() {
        stop()
        messages = []
        error = nil
    }

    /// Replaces the note's text with the suggested version, remembering the old text for Undo.
    func apply(_ messageID: UUID, store: Store) {
        guard let i = messages.firstIndex(where: { $0.id == messageID }),
              let proposal = messages[i].proposal else { return }
        let binding = store.bodyBinding(noteID)
        messages[i].replacedBody = binding.wrappedValue
        binding.wrappedValue = proposal
    }

    func undo(_ messageID: UUID, store: Store) {
        guard let i = messages.firstIndex(where: { $0.id == messageID }),
              let previous = messages[i].replacedBody else { return }
        store.bodyBinding(noteID).wrappedValue = previous
        messages[i].replacedBody = nil
    }

    /// What the model is told: its job, how notes are written, how to hand back changes,
    /// and the note as it is right now (so edits made since the last message are included).
    static func instructions(note: Note, folder: String) -> String {
        """
        You are the writing assistant inside Doris, a to-do and notes app for macOS. The person is \
        looking at one of their notes and chatting with you about it in a small side panel. Help them \
        discuss, understand and improve it.

        How notes are written (plain text, Markdown-style):
        - "# ", "## ", "### " start headings; "- " bullets; "1. " numbered items; "> " quotes.
        - "☐ " starts an open checkbox item and "☑ " a ticked one.
        - **bold**, _italic_, ==highlight==, ~~strikethrough~~ and `code` are inline formatting.
        - [text](https://example.com) is a link.
        - Tables are Markdown pipe tables (a header row, a | --- | row, then rows). A cell starting with \
        "=" is a formula the app calculates, spreadsheet-style: columns A, B, C…, rows numbered from 1 \
        below the header, e.g. =B1*C1, =SUM(B1:B4), =SUM(B) for the whole column, AVERAGE, MIN, MAX, \
        COUNT, ROUND(x, 2), ABS. Keep formulas as formulas when you edit a table.
        - A line like ![image|400](images/ABC.png) is a picture. You can't see it; keep such lines \
        exactly as they are and where they are, unless asked to remove one.

        When the person asks you to change the note (rewrite, fix, shorten, reorganise, add to it, \
        turn it into a checklist and so on): reply with one or two sentences saying what you changed, \
        then the complete new text of the note between <updated_note> and </updated_note> tags, and \
        nothing after the closing tag. Always give the whole note, not only the part that changed, and \
        leave the title out (it's separate). Keep the person's voice, language and spelling conventions, \
        and don't change parts they didn't ask about.

        When they're asking a question or talking the note over, answer briefly and conversationally \
        without the tags. The panel is narrow, so keep replies short and avoid big tables.

        The note's title: \(note.hasOwnTitle ? note.ownTitle : "(none; the first line serves as its name)")
        Its folder: \(folder)
        Today's date: \(Date().formatted(date: .complete, time: .omitted))

        The note's current text:
        <note>
        \(note.body)
        </note>
        """
    }
}

/// Each note keeps its own chat while Doris runs.
@MainActor
final class NoteChats {
    static let shared = NoteChats()
    private var chats: [UUID: NoteChat] = [:]

    func chat(for noteID: UUID) -> NoteChat {
        if let chat = chats[noteID] { return chat }
        let chat = NoteChat(noteID: noteID)
        chats[noteID] = chat
        return chat
    }
}

// MARK: - Panel

/// The chat beside a note: ask about it, or ask for changes and apply them with one click.
struct NoteChatPanel: View {
    @EnvironmentObject var store: Store
    @ObservedObject var chat: NoteChat
    @ObservedObject private var keys = AIKeys.shared
    @AppStorage(AppSettings.aiProviderKey) private var providerID = ""
    @FocusState private var inputFocused: Bool
    let onClose: () -> Void

    private var provider: AIProvider? { AIProvider(rawValue: providerID) }

    private static let suggestions = [
        "Summarise this note",
        "Fix spelling and grammar",
        "Make it clearer and more concise",
        "Turn it into a checklist",
        "What's missing or unclear?",
    ]

    var body: some View {
        VStack(spacing: 0) {
            header
            Theme.hairline.frame(height: 1)
            if let provider, keys.hasKey(provider) {
                conversation
                Theme.hairline.frame(height: 1)
                inputBar
            } else {
                notConnected
            }
        }
        .background(Theme.list)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "sparkles")
                .foregroundStyle(Theme.gradient)
            VStack(alignment: .leading, spacing: 0) {
                Text(provider?.name ?? "AI chat")
                    .font(.system(size: 12, weight: .semibold))
                if let provider {
                    Text(provider.model)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if !chat.messages.isEmpty {
                Button {
                    chat.clear()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                }
                .buttonStyle(.borderless)
                .help("Start a new chat")
            }
            Button(action: onClose) {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .help("Close the chat (⇧⌘J)")
        }
        .font(.caption)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Theme.chrome)
    }

    private var notConnected: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "sparkles")
                .font(.system(size: 26))
                .foregroundStyle(Theme.gradient)
            Text("Connect Claude or ChatGPT")
                .font(.system(size: 13, weight: .semibold))
            Text("Add an API key in Settings, then chat about this note or ask for changes to it.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Open Settings…") { SettingsController.shared.show(tab: .ai) }
                .buttonStyle(.borderedProminent)
            Spacer()
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if chat.messages.isEmpty {
                        intro
                    }
                    ForEach(chat.messages) { message in
                        ChatBubble(message: message, isReplying: chat.isReplying && message.id == chat.messages.last?.id,
                                   apply: { chat.apply(message.id, store: store) },
                                   undo: { chat.undo(message.id, store: store) })
                            .id(message.id)
                    }
                    if chat.isReplying && chat.messages.last?.role == .user {
                        TypingIndicator()
                    }
                    if let error = chat.error {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.orange)
                            .textSelection(.enabled)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(12)
            }
            .onChange(of: chat.messages.last?.text) { _ in proxy.scrollTo("bottom", anchor: .bottom) }
            .onChange(of: chat.messages.count) { _ in
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Ask about this note, or ask for changes. Suggested changes wait for you to apply them.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            ForEach(Self.suggestions, id: \.self) { suggestion in
                Button {
                    chat.send(suggestion, store: store)
                } label: {
                    Text(suggestion)
                        .font(.system(size: 12))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Theme.raised, in: Capsule())
                        .overlay(Capsule().strokeBorder(Theme.hairline))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 6) {
            TextField("Ask, or ask for a change…", text: $chat.input, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .lineLimit(1...6)
                .focused($inputFocused)
                .onSubmit { chat.send(chat.input, store: store) }
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
                .modifier(ThemedFieldBackground(focused: inputFocused))
            if chat.isReplying {
                Button(action: chat.stop) {
                    Image(systemName: "stop.circle.fill").font(.system(size: 20))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.accent)
                .help("Stop")
            } else {
                Button {
                    chat.send(chat.input, store: store)
                } label: {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 20))
                }
                .buttonStyle(.plain)
                .foregroundStyle(chat.input.trimmingCharacters(in: .whitespaces).isEmpty
                                 ? AnyShapeStyle(.tertiary) : AnyShapeStyle(Theme.accent))
                .disabled(chat.input.trimmingCharacters(in: .whitespaces).isEmpty)
                .help("Send (Return)")
            }
        }
        .padding(10)
        .onAppear { inputFocused = true }
    }
}

/// A message: the person's on the right, the model's on the left with any suggested change below it.
struct ChatBubble: View {
    let message: ChatMessage
    let isReplying: Bool
    let apply: () -> Void
    let undo: () -> Void
    @State private var showingChange = false

    var body: some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 30)
                Text(message.text)
                    .font(.system(size: 12.5))
                    .textSelection(.enabled)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Theme.accent.opacity(0.2), in: RoundedRectangle(cornerRadius: 10))
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                let shown = message.visibleText
                if !shown.isEmpty {
                    Text(markdown(shown))
                        .font(.system(size: 12.5))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                } else if isReplying && !message.isWritingProposal {
                    TypingIndicator()
                }
                if message.isWritingProposal {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Writing the changes…").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                } else if let proposal = message.proposal {
                    changeCard(proposal)
                }
            }
        }
    }

    private func changeCard(_ proposal: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: message.replacedBody == nil ? "doc.badge.ellipsis" : "checkmark.circle.fill")
                    .foregroundStyle(Theme.accent)
                Text(message.replacedBody == nil ? "Suggested change to the note" : "Applied to the note")
                    .font(.system(size: 11, weight: .semibold))
                Spacer(minLength: 0)
            }
            if showingChange {
                ScrollView {
                    Text(proposal)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 220)
                .padding(6)
                .background(Theme.editor, in: RoundedRectangle(cornerRadius: 6))
            }
            HStack(spacing: 8) {
                if message.replacedBody == nil {
                    Button("Apply", action: apply)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .help("Replace the note's text with this version")
                } else {
                    Button("Undo", action: undo)
                        .controlSize(.small)
                        .help("Put the note back as it was")
                }
                Button(showingChange ? "Hide" : "Show") { showingChange.toggle() }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(proposal, forType: .string)
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
            }
        }
        .padding(10)
        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.accent.opacity(0.5)))
    }

    private func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text,
                               options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }
}

/// Three dots that pulse while the model is thinking.
struct TypingIndicator: View {
    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate * 4
            HStack(spacing: 4) {
                ForEach(0..<3) { i in
                    Circle()
                        .fill(Theme.accent)
                        .frame(width: 5, height: 5)
                        .opacity(0.3 + 0.7 * max(0, sin(t - Double(i) * 0.9)))
                }
            }
            .padding(.vertical, 4)
        }
    }
}
