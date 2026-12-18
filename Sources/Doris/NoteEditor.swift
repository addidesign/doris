import AppKit
import SwiftUI

// MARK: - Slash commands

struct SlashCommand: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let symbol: String
    var color: Color? = nil
    /// Lowercase words the typed text after "/" is matched against.
    let keywords: [String]
    /// Only listed once you start typing (used for the per-folder and per-label commands).
    var searchOnly = false
    let run: (NoteEditorCoordinator) -> Void

    func matches(_ query: String) -> Bool {
        if query.isEmpty { return !searchOnly }
        let squashed = title.lowercased().replacingOccurrences(of: " ", with: "")
        return keywords.contains { $0.hasPrefix(query) } || squashed.contains(query)
    }

    func isExactMatch(_ query: String) -> Bool { keywords.contains(query) }
}

/// What the floating command menu shows. Shared by the text view and the SwiftUI overlay.
final class SlashMenuModel: ObservableObject {
    @Published var isOpen = false
    @Published var items: [SlashCommand] = []
    @Published var selected = 0
    @Published var query = ""
    /// Caret position in the editor, top-left origin.
    @Published var anchor: CGRect = .zero
    @Published var toast: String?

    var onChoose: ((Int) -> Void)?

    static let rowHeight: CGFloat = 38
    var height: CGFloat { min(CGFloat(items.count) * Self.rowHeight + 8, 270) }

    func choose(_ index: Int) { onChoose?(index) }

    func showToast(_ message: String) {
        toast = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            if self?.toast == message { self?.toast = nil }
        }
    }
}

// MARK: - Editor view

/// The note editor: plain text with light styling, and a "/" command menu.
struct NoteEditor: View {
    @EnvironmentObject var store: Store
    let noteID: UUID
    let autoFocus: Bool
    /// Called for Esc when the command menu is closed. Return true if handled.
    var onEscape: () -> Bool = { false }

    @StateObject private var menu = SlashMenuModel()

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                NoteTextView(store: store, noteID: noteID, text: store.bodyBinding(noteID),
                             menu: menu, autoFocus: autoFocus, onEscape: onEscape)

                if store.notes.first(where: { $0.id == noteID })?.body.isEmpty ?? true {
                    Text("Start typing, or type / for commands")
                        .font(.system(size: NoteStyler.bodySize))
                        .foregroundStyle(.tertiary)
                        .padding(.leading, NoteTextView.inset.width + 5)
                        .padding(.top, NoteTextView.inset.height)
                        .allowsHitTesting(false)
                }

                if menu.isOpen {
                    SlashMenuView(menu: menu)
                        .offset(menuOffset(in: geo.size))
                        .transition(.opacity)
                }

                if let toast = menu.toast {
                    Text(toast)
                        .font(.callout)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.regularMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.1)))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, 12)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.12), value: menu.isOpen)
            .animation(.easeOut(duration: 0.2), value: menu.toast)
        }
    }

    /// Below the caret, or above it if there's no room; always inside the editor.
    private func menuOffset(in size: CGSize) -> CGSize {
        let width = SlashMenuView.width
        let caret = menu.anchor
        var y = caret.maxY + 4
        if y + menu.height > size.height { y = caret.minY - 4 - menu.height }
        y = max(4, min(y, size.height - menu.height - 4))
        let x = max(4, min(caret.minX - 8, size.width - width - 4))
        return CGSize(width: x, height: y)
    }
}

struct SlashMenuView: View {
    @ObservedObject var menu: SlashMenuModel
    static let width: CGFloat = 260

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(menu.items.enumerated()), id: \.element.id) { index, command in
                        Button {
                            menu.choose(index)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: command.symbol)
                                    .font(.system(size: 13))
                                    .foregroundStyle(command.color ?? .secondary)
                                    .frame(width: 20)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(command.title).font(.system(size: 13))
                                    Text(command.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 8)
                            .frame(height: SlashMenuModel.rowHeight)
                            .background(index == menu.selected ? Theme.accent.opacity(0.22) : .clear,
                                        in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .id(command.id)
                        .onHover { if $0 { menu.selected = index } }
                    }
                }
                .padding(4)
            }
            .onChange(of: menu.selected) { index in
                guard menu.items.indices.contains(index) else { return }
                proxy.scrollTo(menu.items[index].id)
            }
        }
        .frame(width: Self.width, height: menu.height)
        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.hairline))
        .shadow(color: .black.opacity(0.18), radius: 10, y: 3)
    }
}

// MARK: - AppKit text view

struct NoteTextView: NSViewRepresentable {
    let store: Store
    let noteID: UUID
    @Binding var text: String
    let menu: SlashMenuModel
    let autoFocus: Bool
    let onEscape: () -> Bool

    static let inset = NSSize(width: 10, height: 10)

    func makeCoordinator() -> NoteEditorCoordinator { NoteEditorCoordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(containerSize: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layout.addTextContainer(container)

        let textView = NoteNSTextView(frame: .zero, textContainer: container)
        textView.isRichText = true          // needed for the per-line styling; only plain text is saved
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        // Ember caret and selection, to match the rest of Doris.
        textView.insertionPointColor = Theme.nsAccent
        textView.selectedTextAttributes = [.backgroundColor: Theme.nsAccent.withAlphaComponent(0.3)]
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainerInset = Self.inset
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.font = NoteStyler.baseFont
        textView.string = text
        textView.delegate = context.coordinator
        NoteStyler.apply(to: textView)

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.documentView = textView

        context.coordinator.textView = textView
        context.coordinator.connectMenu()

        if autoFocus {
            DispatchQueue.main.async {
                textView.window?.makeFirstResponder(textView)
                textView.setSelectedRange(NSRange(location: (textView.string as NSString).length, length: 0))
            }
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView, textView.string != text else { return }
        textView.string = text
        NoteStyler.apply(to: textView)
    }
}

/// Lets checkboxes (☐ / ☑) at the start of a line be ticked with a click.
final class NoteNSTextView: NSTextView {
    static let unchecked: unichar = 0x2610 // ☐
    static let checked: unichar = 0x2611   // ☑

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let index = checkboxIndex(at: point) {
            let s = string as NSString
            let replacement = s.character(at: index) == Self.unchecked ? "☑" : "☐"
            let range = NSRange(location: index, length: 1)
            if shouldChangeText(in: range, replacementString: replacement) {
                textStorage?.replaceCharacters(in: range, with: replacement)
                didChangeText()
            }
            return
        }
        super.mouseDown(with: event)
    }

    private func checkboxIndex(at point: NSPoint) -> Int? {
        guard let layout = layoutManager, let container = textContainer else { return nil }
        let s = string as NSString
        let insertion = characterIndexForInsertion(at: point)
        for index in [insertion, insertion - 1] where index >= 0 && index < s.length {
            let c = s.character(at: index)
            guard c == Self.unchecked || c == Self.checked else { continue }
            guard index == 0 || s.character(at: index - 1) == 0x0A else { continue }
            let glyphs = layout.glyphRange(forCharacterRange: NSRange(location: index, length: 1), actualCharacterRange: nil)
            let rect = layout.boundingRect(forGlyphRange: glyphs, in: container)
                .offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
                .insetBy(dx: -3, dy: -2)
            if rect.contains(point) { return index }
        }
        return nil
    }
}

// MARK: - Coordinator

final class NoteEditorCoordinator: NSObject, NSTextViewDelegate {
    var parent: NoteTextView
    weak var textView: NSTextView?

    /// Range of the "/word" being typed.
    private var tokenRange: NSRange?
    /// Escape closes the menu for this "/" until it's typed again.
    private var dismissedTokenStart: Int?

    init(_ parent: NoteTextView) { self.parent = parent }

    private var menu: SlashMenuModel { parent.menu }
    private var store: Store { parent.store }
    private var note: Note? { store.notes.first { $0.id == parent.noteID } }

    func connectMenu() {
        menu.onChoose = { [weak self] index in self?.choose(index) }
    }

    // MARK: Text changes

    func textDidChange(_ notification: Notification) {
        guard let textView else { return }
        parent.text = textView.string
        // Restyling while an input method is composing text would interrupt it.
        if !textView.hasMarkedText() { NoteStyler.apply(to: textView) }
        updateMenu()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        if menu.isOpen { updateMenu() }
    }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if menu.isOpen, !menu.items.isEmpty {
            switch selector {
            case #selector(NSResponder.moveDown(_:)):
                menu.selected = (menu.selected + 1) % menu.items.count
                return true
            case #selector(NSResponder.moveUp(_:)):
                menu.selected = (menu.selected - 1 + menu.items.count) % menu.items.count
                return true
            case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)):
                choose(menu.selected)
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                dismissedTokenStart = tokenRange?.location
                closeMenu()
                return true
            default:
                break
            }
        }
        if selector == #selector(NSResponder.insertNewline(_:)) {
            return continueList()
        }
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            return parent.onEscape()
        }
        return false
    }

    // MARK: Menu

    private func updateMenu() {
        guard let textView, let token = currentToken(in: textView) else {
            dismissedTokenStart = nil
            closeMenu()
            return
        }
        guard token.location != dismissedTokenStart else { return }

        let s = textView.string as NSString
        let query = s.substring(with: NSRange(location: token.location + 1, length: token.length - 1)).lowercased()
        let items = commands()
            .filter { $0.matches(query) }
            .enumerated()
            .sorted { a, b in
                let ae = a.element.isExactMatch(query), be = b.element.isExactMatch(query)
                return ae != be ? ae : a.offset < b.offset
            }
            .map(\.element)

        guard !items.isEmpty else { closeMenu(); return }
        if query != menu.query || !menu.isOpen { menu.selected = 0 }
        tokenRange = token
        menu.query = query
        menu.items = items
        menu.anchor = caretRect(in: textView)
        menu.isOpen = true
    }

    private func closeMenu() {
        tokenRange = nil
        if menu.isOpen { menu.isOpen = false }
        menu.query = ""
    }

    private func choose(_ index: Int) {
        guard let textView, menu.items.indices.contains(index),
              let token = currentToken(in: textView) else { closeMenu(); return }
        let command = menu.items[index]
        closeMenu()
        tokenRange = token
        textView.window?.makeFirstResponder(textView)
        command.run(self)
        tokenRange = nil
    }

    /// The "/word" right before the caret: "/" at the start of a line or after a space,
    /// followed only by letters, digits or "-".
    private func currentToken(in textView: NSTextView) -> NSRange? {
        let selection = textView.selectedRange()
        guard selection.length == 0 else { return nil }
        let s = textView.string as NSString
        var i = selection.location
        while i > 0 {
            let c = s.character(at: i - 1)
            if c == 0x2F { // "/"
                let start = i - 1
                if start == 0 || isWhitespace(s.character(at: start - 1)) {
                    return NSRange(location: start, length: selection.location - start)
                }
                return nil
            }
            guard isWordCharacter(c), selection.location - i < 24 else { return nil }
            i -= 1
        }
        return nil
    }

    private func isWordCharacter(_ c: unichar) -> Bool {
        guard let scalar = UnicodeScalar(c) else { return false }
        return CharacterSet.alphanumerics.contains(scalar) || c == 0x2D
    }

    private func isWhitespace(_ c: unichar) -> Bool {
        guard let scalar = UnicodeScalar(c) else { return false }
        return CharacterSet.whitespacesAndNewlines.contains(scalar)
    }

    /// The caret's rectangle in the scroll view, with a top-left origin (matching SwiftUI).
    private func caretRect(in textView: NSTextView) -> CGRect {
        guard let window = textView.window, let scroll = textView.enclosingScrollView else { return .zero }
        let screenRect = textView.firstRect(forCharacterRange: textView.selectedRange(), actualRange: nil)
        let windowRect = window.convertFromScreen(screenRect)
        let local = scroll.convert(windowRect, from: nil)
        let top = scroll.isFlipped ? local.minY : scroll.bounds.height - local.maxY
        return CGRect(x: local.minX, y: top, width: max(local.width, 1), height: max(local.height, 16))
    }

    // MARK: Editing helpers (used by commands)

    private var string: NSString { (textView?.string ?? "") as NSString }

    private func replace(_ range: NSRange, with text: String, caret: Int? = nil) {
        guard let textView, textView.shouldChangeText(in: range, replacementString: text) else { return }
        textView.textStorage?.replaceCharacters(in: range, with: text)
        textView.didChangeText()
        let newCaret = caret ?? range.location + (text as NSString).length
        textView.setSelectedRange(NSRange(location: newCaret, length: 0))
    }

    /// Deletes the "/word" (and a space before it, if it was at the end of a line). Returns the caret position.
    @discardableResult
    private func removeToken() -> Int {
        guard var range = tokenRange else { return textView?.selectedRange().location ?? 0 }
        let s = string
        let end = range.location + range.length
        let atLineEnd = end == s.length || s.character(at: end) == 0x0A
        if atLineEnd, range.location > 0, s.character(at: range.location - 1) == 0x20 {
            range = NSRange(location: range.location - 1, length: range.length + 1)
        }
        replace(range, with: "")
        tokenRange = nil
        return range.location
    }

    static let listPrefix = try! NSRegularExpression(pattern: "^(#{1,3} |- |> |☐ |☑ |\\d+\\. )")

    private func currentLine(at location: Int) -> (range: NSRange, text: String, prefixLength: Int) {
        let s = string
        var range = s.lineRange(for: NSRange(location: location, length: 0))
        if range.length > 0, NSMaxRange(range) <= s.length, s.character(at: NSMaxRange(range) - 1) == 0x0A {
            range.length -= 1
        }
        let text = s.substring(with: range)
        let match = Self.listPrefix.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length))
        return (range, text, match?.range.length ?? 0)
    }

    /// Turns the current line into a heading, list item, quote... (or plain text with "").
    func setLinePrefix(_ prefix: String) {
        let caret = removeToken()
        let line = currentLine(at: caret)
        let oldPrefix = NSRange(location: line.range.location, length: line.prefixLength)
        let delta = (prefix as NSString).length - line.prefixLength
        replace(oldPrefix, with: prefix, caret: max(line.range.location + (prefix as NSString).length, caret + delta))
    }

    func insert(_ text: String, caretOffset: Int? = nil) {
        let caret = removeToken()
        let length = (text as NSString).length
        replace(NSRange(location: caret, length: 0), with: text, caret: caret + (caretOffset ?? length))
    }

    /// Puts a block (divider, code block) on lines of its own.
    func insertBlock(_ block: String, caretOffset: Int? = nil) {
        let caret = removeToken()
        let line = currentLine(at: caret)
        let lineIsEmpty = line.text.trimmingCharacters(in: .whitespaces).isEmpty
        if lineIsEmpty {
            let offset = caretOffset ?? (block as NSString).length
            replace(line.range, with: block, caret: line.range.location + offset)
        } else {
            let at = NSMaxRange(line.range)
            let text = "\n" + block
            replace(NSRange(location: at, length: 0), with: text, caret: at + 1 + (caretOffset ?? (block as NSString).length))
        }
    }

    func sendLineToTodos() {
        let caret = removeToken()
        let line = currentLine(at: caret)
        let title = (line.text as NSString).substring(from: line.prefixLength).trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else {
            NSSound.beep()
            menu.showToast("Type the to-do first, then /todo")
            return
        }
        store.addTodo(title, folderID: note?.folderID, tagIDs: note?.tagIDs ?? [])
        menu.showToast("Added a to-do in \(store.folderPath(note?.folderID))")
    }

    func toggleLabel(_ tag: Tag) {
        removeToken()
        let had = note?.tagIDs.contains(tag.id) ?? false
        store.toggleTag(.note(parent.noteID), tag.id)
        menu.showToast(had ? "Removed label \(tag.name)" : "Added label \(tag.name)")
    }

    func moveNote(to folderID: UUID?) {
        removeToken()
        store.setFolder(.note(parent.noteID), to: folderID)
        menu.showToast("Moved to \(store.folderPath(folderID))")
    }

    /// Return on a list line starts the next item; on an empty item it ends the list.
    private func continueList() -> Bool {
        guard let textView, textView.selectedRange().length == 0 else { return false }
        let caret = textView.selectedRange().location
        let line = currentLine(at: caret)
        guard line.prefixLength > 0, caret >= line.range.location + line.prefixLength else { return false }

        let prefix = (line.text as NSString).substring(to: line.prefixLength)
        guard !prefix.hasPrefix("#") else { return false }

        if line.text.count == prefix.count {
            replace(line.range, with: "")
            return true
        }
        var next = prefix
        if prefix == "☑ " { next = "☐ " }
        if let number = Int(prefix.dropLast(2)) { next = "\(number + 1). " }
        replace(NSRange(location: caret, length: 0), with: "\n" + next)
        return true
    }

    // MARK: Command list

    private func commands() -> [SlashCommand] {
        var list: [SlashCommand] = [
            SlashCommand(id: "todo", title: "Make To-Do", subtitle: "Turn this line into a to-do",
                         symbol: "checklist", keywords: ["todo", "task", "send"]) { $0.sendLineToTodos() },
            SlashCommand(id: "check", title: "Checkbox", subtitle: "☐ Click it to tick it off",
                         symbol: "checkmark.square", keywords: ["checkbox", "check", "box"]) { $0.setLinePrefix("☐ ") },
            SlashCommand(id: "h1", title: "Heading 1", subtitle: "Big section heading",
                         symbol: "textformat.size.larger", keywords: ["h1", "heading", "title"]) { $0.setLinePrefix("# ") },
            SlashCommand(id: "h2", title: "Heading 2", subtitle: "Medium heading",
                         symbol: "textformat.size", keywords: ["h2", "heading", "subheading"]) { $0.setLinePrefix("## ") },
            SlashCommand(id: "h3", title: "Heading 3", subtitle: "Small heading",
                         symbol: "textformat.size.smaller", keywords: ["h3", "heading"]) { $0.setLinePrefix("### ") },
            SlashCommand(id: "bullet", title: "Bullet List", subtitle: "- Simple list",
                         symbol: "list.bullet", keywords: ["bullet", "list", "ul"]) { $0.setLinePrefix("- ") },
            SlashCommand(id: "numbered", title: "Numbered List", subtitle: "1. Ordered list",
                         symbol: "list.number", keywords: ["numbered", "number", "ol", "list"]) { $0.setLinePrefix("1. ") },
            SlashCommand(id: "quote", title: "Quote", subtitle: "> Set text apart",
                         symbol: "text.quote", keywords: ["quote", "blockquote"]) { $0.setLinePrefix("> ") },
            SlashCommand(id: "text", title: "Plain Text", subtitle: "Remove heading or list style",
                         symbol: "text.alignleft", keywords: ["text", "plain", "paragraph"]) { $0.setLinePrefix("") },
            SlashCommand(id: "divider", title: "Divider", subtitle: "A line across the note",
                         symbol: "minus", keywords: ["divider", "line", "hr", "separator"]) {
                $0.insertBlock(String(repeating: "─", count: 24) + "\n")
            },
            SlashCommand(id: "code", title: "Code Block", subtitle: "Monospaced text",
                         symbol: "chevron.left.forwardslash.chevron.right", keywords: ["code", "monospace"]) {
                $0.insertBlock("```\n\n```", caretOffset: 4)
            },
            SlashCommand(id: "date", title: "Today's Date", subtitle: Date().formatted(date: .long, time: .omitted),
                         symbol: "calendar", keywords: ["date", "today"]) {
                $0.insert(Date().formatted(date: .long, time: .omitted))
            },
            SlashCommand(id: "time", title: "Current Time", subtitle: Date().formatted(date: .omitted, time: .shortened),
                         symbol: "clock", keywords: ["time", "now"]) {
                $0.insert(Date().formatted(date: .omitted, time: .shortened))
            },
            SlashCommand(id: "datetime", title: "Date and Time", subtitle: Date().formatted(date: .abbreviated, time: .shortened),
                         symbol: "calendar.badge.clock", keywords: ["datetime", "now", "timestamp"]) {
                $0.insert(Date().formatted(date: .abbreviated, time: .shortened))
            },
        ]

        let current = note
        for tag in store.sortedTags {
            let has = current?.tagIDs.contains(tag.id) ?? false
            let name = tag.name.lowercased().replacingOccurrences(of: " ", with: "")
            list.append(SlashCommand(id: "tag:\(tag.id)", title: "\(has ? "Remove" : "Add") Label: \(tag.name)",
                                     subtitle: has ? "Take this label off the note" : "Label this note",
                                     symbol: "tag.fill", color: tag.color.color,
                                     keywords: ["label" + name, "tag" + name, name, "label", "tag"],
                                     searchOnly: true) { $0.toggleLabel(tag) })
        }

        list.append(SlashCommand(id: "move:inbox", title: "Move to \(Store.inboxName)", subtitle: "Take the note out of its folder",
                                 symbol: "tray", keywords: ["move", "inbox", "folder"], searchOnly: true) { $0.moveNote(to: nil) })
        for (folder, _) in store.flattenedFolders() where folder.id != current?.folderID {
            let name = folder.name.lowercased().replacingOccurrences(of: " ", with: "")
            list.append(SlashCommand(id: "move:\(folder.id)", title: "Move to \(folder.name)",
                                     subtitle: store.folderPath(folder.id), symbol: "folder",
                                     keywords: ["move" + name, "folder" + name, name, "move", "folder"],
                                     searchOnly: true) { $0.moveNote(to: folder.id) })
        }
        return list
    }
}

// MARK: - Styling

/// Styles headings, quotes, checkboxes and code while keeping the note as plain text.
enum NoteStyler {
    /// Body text size, and the extra space between lines (on top of the font's own line height).
    static let bodySize: CGFloat = 14
    static let lineSpacing: CGFloat = 5
    static let baseFont = NSFont.systemFont(ofSize: bodySize)

    /// Spacing added below every line. Extra space goes below, so the first line stays put.
    static let paragraphStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = lineSpacing
        return style
    }()

    static func apply(to textView: NSTextView) {
        guard let storage = textView.textStorage else { return }
        let s = storage.string as NSString
        let full = NSRange(location: 0, length: s.length)
        let base: [NSAttributedString.Key: Any] = [.font: baseFont, .foregroundColor: NSColor.textColor,
                                                   .paragraphStyle: paragraphStyle]

        storage.beginEditing()
        storage.setAttributes(base, range: full)
        var inCode = false
        s.enumerateSubstrings(in: full, options: [.byLines, .substringNotRequired]) { _, line, _, _ in
            let text = s.substring(with: line)
            func style(_ attrs: [NSAttributedString.Key: Any], _ range: NSRange = line) {
                storage.addAttributes(attrs, range: range)
            }
            func dimPrefix(_ length: Int) {
                style([.foregroundColor: NSColor.tertiaryLabelColor], NSRange(location: line.location, length: length))
            }

            if text.hasPrefix("```") {
                inCode.toggle()
                style([.font: NSFont.monospacedSystemFont(ofSize: 13, weight: .regular),
                       .foregroundColor: NSColor.tertiaryLabelColor])
            } else if inCode {
                style([.font: NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)])
            } else if text.hasPrefix("# ") {
                style([.font: Theme.roundedFont(size: 24, weight: .bold)]); dimPrefix(2)
            } else if text.hasPrefix("## ") {
                style([.font: Theme.roundedFont(size: 19, weight: .bold)]); dimPrefix(3)
            } else if text.hasPrefix("### ") {
                style([.font: Theme.roundedFont(size: 16, weight: .semibold),
                       .foregroundColor: Theme.nsAccent]); dimPrefix(4)
            } else if text.hasPrefix("> ") {
                style([.foregroundColor: NSColor.secondaryLabelColor,
                       .font: NSFontManager.shared.convert(baseFont, toHaveTrait: .italicFontMask)])
                dimPrefix(2)
            } else if text.hasPrefix("☑ ") {
                style([.foregroundColor: NSColor.secondaryLabelColor,
                       .strikethroughStyle: NSUnderlineStyle.single.rawValue])
                style([.foregroundColor: Theme.nsAccent, .strikethroughStyle: 0],
                      NSRange(location: line.location, length: 1))
            } else if text.hasPrefix("☐ ") {
                style([.foregroundColor: NSColor.secondaryLabelColor], NSRange(location: line.location, length: 1))
            } else if text.hasPrefix("- ") {
                style([.foregroundColor: Theme.nsAccent], NSRange(location: line.location, length: 1))
            } else if text.hasPrefix("─") {
                style([.foregroundColor: NSColor.tertiaryLabelColor])
            }
        }
        storage.endEditing()
        textView.typingAttributes = base
    }
}
