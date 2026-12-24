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
    /// When this changes, the cursor moves into the text (e.g. Return in the title).
    var focusToken = 0
    /// Called for Esc when the command menu is closed. Return true if handled.
    var onEscape: () -> Bool = { false }

    @StateObject private var menu = SlashMenuModel()
    @AppStorage(AppSettings.noteFontSizeKey) private var fontSize = AppSettings.defaultNoteFontSize

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                NoteTextView(store: store, noteID: noteID, text: store.bodyBinding(noteID),
                             menu: menu, autoFocus: autoFocus, focusToken: focusToken, fontSize: fontSize,
                             onEscape: onEscape)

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
    let focusToken: Int
    let fontSize: Double
    let onEscape: () -> Bool

    /// Space around the text. The note's header lines up with it.
    static let inset = NSSize(width: 20, height: 6)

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
        textView.isAutomaticLinkDetectionEnabled = false   // Doris finds links itself, in the Markdown
        textView.linkTextAttributes = [.foregroundColor: Theme.nsAccent,
                                       .underlineStyle: NSUnderlineStyle.single.rawValue,
                                       .cursor: NSCursor.pointingHand]
        textView.startFollowingSpellingSettings()
        textView.font = NoteStyler.baseFont
        textView.imagesURL = store.imagesURL
        textView.saveImage = { [store] source in
            switch source {
            case .file(let url): return store.saveImage(copying: url)
            case .png(let data): return store.saveImage(png: data)
            }
        }
        textView.registerForDraggedTypes(NoteNSTextView.imageDragTypes)
        textView.textStorage?.setAttributedString(NoteImages.attributed(body: text, imagesURL: store.imagesURL))
        textView.delegate = context.coordinator
        NoteStyler.apply(to: textView)

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.documentView = textView

        context.coordinator.textView = textView
        context.coordinator.focusToken = focusToken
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
        if focusToken != context.coordinator.focusToken, let textView = context.coordinator.textView {
            context.coordinator.focusToken = focusToken
            DispatchQueue.main.async {
                textView.window?.makeFirstResponder(textView)
                textView.setSelectedRange(NSRange(location: 0, length: 0))
            }
        }
        // Settings → General changed the text size: restyle at the new size.
        if fontSize != context.coordinator.fontSize, let textView = context.coordinator.textView {
            context.coordinator.fontSize = fontSize
            textView.font = NoteStyler.baseFont
            NoteStyler.apply(to: textView)
            textView.needsDisplay = true
        }
        guard let textView = context.coordinator.textView, let storage = textView.textStorage,
              NoteImages.body(from: storage) != text else { return }
        storage.setAttributedString(NoteImages.attributed(body: text, imagesURL: store.imagesURL))
        NoteStyler.apply(to: textView)
    }
}

/// Lets checkboxes (☐ / ☑) at the start of a line be ticked with a click, and takes pictures:
/// dropped image files, the screenshot thumbnail, or a pasted image. Double-click a picture to open it.
final class NoteNSTextView: SpellingTextView {
    static let unchecked: unichar = 0x2610 // ☐
    static let checked: unichar = 0x2611   // ☑

    enum ImageSource {
        case file(URL)
        case png(Data)
    }

    /// Where the note's pictures are, and how to save a new one (returns its file name).
    var imagesURL: URL?
    var saveImage: ((ImageSource) -> String?)?

    static var imageDragTypes: [NSPasteboard.PasteboardType] {
        [.fileURL, .png, .tiff] + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }
    }

    override func registerForDraggedTypes(_ newTypes: [NSPasteboard.PasteboardType]) {
        // Keep the text view's own types (text, links) as well as the image ones.
        super.registerForDraggedTypes(Array(Set(registeredDraggedTypes + newTypes)))
    }

    // MARK: Dropping pictures

    /// A note dragged in the sidebar or a card dragged on the board; never dropped into text.
    private func isSidebarNote(_ sender: NSDraggingInfo) -> Bool {
        guard let text = sender.draggingPasteboard.string(forType: .string) else { return false }
        return text.hasPrefix(NoteReorderDrop.prefix) || text.hasPrefix(KanbanCardDrop.prefix)
            || text.hasPrefix(FolderDrop.prefix)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if isSidebarNote(sender) { return [] }
        return NoteImages.hasImage(on: sender.draggingPasteboard) ? dragUpdate(sender) : super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        if isSidebarNote(sender) { return [] }
        return NoteImages.hasImage(on: sender.draggingPasteboard) ? dragUpdate(sender) : super.draggingUpdated(sender)
    }

    /// Shows where the picture will go by moving the caret there.
    private func dragUpdate(_ sender: NSDraggingInfo) -> NSDragOperation {
        let point = convert(sender.draggingLocation, from: nil)
        setSelectedRange(NSRange(location: characterIndexForInsertion(at: point), length: 0))
        return .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if isSidebarNote(sender) { return false }
        let pasteboard = sender.draggingPasteboard
        guard NoteImages.hasImage(on: pasteboard) else { return super.performDragOperation(sender) }
        let index = characterIndexForInsertion(at: convert(sender.draggingLocation, from: nil))
        window?.makeFirstResponder(self)
        return takeImages(from: pasteboard, at: index)
    }

    // MARK: Pasting pictures

    override func paste(_ sender: Any?) {
        let pasteboard = NSPasteboard.general
        // A pasted Markdown table becomes a table, and picture lines copied from a note become pictures.
        if let copied = pasteboard.string(forType: .string), let imagesURL,
           NoteTable.block.firstMatch(in: copied, range: NSRange(location: 0, length: (copied as NSString).length)) != nil
            || NoteImages.imageLine.firstMatch(in: copied, range: NSRange(location: 0, length: (copied as NSString).length)) != nil {
            let converted = NoteImages.attributed(body: copied, imagesURL: imagesURL)
            let range = selectedRange()
            replaceFormatted(range, with: converted)
            setSelectedRange(NSRange(location: range.location + converted.length, length: 0))
            return
        }
        // Pasting a web address over selected text turns the text into a link.
        if selectedRange().length > 0, let copied = pasteboard.string(forType: .string),
           let url = Self.webAddress(copied), !(string as NSString).substring(with: selectedRange()).contains("\n") {
            makeLink(selectedRange(), url: url)
            return
        }
        // Text wins over a picture, except for image files copied in Finder.
        let hasText = pasteboard.string(forType: .string) != nil
        if !NoteImages.imageFileURLs(on: pasteboard).isEmpty || (!hasText && NoteImages.hasImage(on: pasteboard)) {
            if takeImages(from: pasteboard, at: selectedRange().location, replacing: selectedRange()) { return }
        }
        super.paste(sender)
    }

    /// Saves the pictures on a pasteboard and puts them in the note. Returns false if there were none.
    private func takeImages(from pasteboard: NSPasteboard, at index: Int, replacing: NSRange? = nil) -> Bool {
        let urls = NoteImages.imageFileURLs(on: pasteboard)
        if !urls.isEmpty {
            insertImages(urls.compactMap { saveImage?(.file($0)) }, at: index, replacing: replacing)
            return true
        }
        let promises = NoteImages.imagePromises(on: pasteboard)
        if !promises.isEmpty {
            // The files arrive a moment later; each goes after the one before.
            let folder = FileManager.default.temporaryDirectory
                .appendingPathComponent("DorisDrops-\(UUID().uuidString)", isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var next = index
            for promise in promises {
                promise.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: .main) { [weak self] url, error in
                    guard let self, error == nil, let file = self.saveImage?(.file(url)) else { return }
                    next = self.insertImages([file], at: min(next, (self.string as NSString).length))
                }
            }
            return true
        }
        if let png = NoteImages.pngData(on: pasteboard), let file = saveImage?(.png(png)) {
            insertImages([file], at: index, replacing: replacing)
            return true
        }
        return false
    }

    /// Puts pictures into the note at `index`, each on a line of its own. Returns the position after them.
    @discardableResult
    private func insertImages(_ files: [String], at index: Int, replacing: NSRange? = nil) -> Int {
        guard let imagesURL, let storage = textStorage, !files.isEmpty else { return index }
        let range = replacing ?? NSRange(location: index, length: 0)
        let s = string as NSString
        let start = range.location, end = NSMaxRange(range)
        let insert = NSMutableAttributedString()
        if start > 0 && s.character(at: start - 1) != 0x0A { insert.append(NSAttributedString(string: "\n")) }
        for (i, file) in files.enumerated() {
            if i > 0 { insert.append(NSAttributedString(string: "\n")) }
            insert.append(NoteImages.picture(file: file, imagesURL: imagesURL))
        }
        // Always leave a line after the picture to keep writing on.
        if end >= s.length || s.character(at: end) != 0x0A { insert.append(NSAttributedString(string: "\n")) }

        guard shouldChangeText(in: range, replacementString: insert.string) else { return index }
        storage.replaceCharacters(in: range, with: insert)
        didChangeText()
        let after = start + insert.length
        setSelectedRange(NSRange(location: after, length: 0))
        scrollRangeToVisible(NSRange(location: after, length: 0))
        return after
    }

    // MARK: Resizing pictures

    /// The picture showing its grip, and the one being resized.
    private var hoveredPicture: Int?
    private var resizing: (index: Int, startX: CGFloat, startWidth: CGFloat)?
    private var pictureTracking: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let pictureTracking { removeTrackingArea(pictureTracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        pictureTracking = area
    }

    /// The picture under a point: its character index and where it's drawn, in this view's coordinates.
    private func picture(at point: NSPoint) -> (index: Int, frame: NSRect)? {
        guard let layout = layoutManager, let container = textContainer, let storage = textStorage else { return nil }
        let local = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        let glyph = layout.glyphIndex(for: local, in: container)
        let index = layout.characterIndexForGlyph(at: glyph)
        guard NoteImages.file(at: index, in: storage) != nil, let frame = pictureFrame(glyph: glyph),
              frame.insetBy(dx: -4, dy: -4).contains(point) else { return nil }
        return (index, frame)
    }

    private func pictureFrame(glyph: Int) -> NSRect? {
        guard let layout = layoutManager else { return nil }
        let size = layout.attachmentSize(forGlyphAt: glyph)
        guard size.width > 0 else { return nil }
        let line = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let location = layout.location(forGlyphAt: glyph)   // x, and the baseline the picture sits on
        return NSRect(x: line.minX + location.x + textContainerOrigin.x,
                      y: line.minY + location.y - size.height + textContainerOrigin.y,
                      width: size.width, height: size.height)
    }

    private func pictureFrame(index: Int) -> NSRect? {
        guard let layout = layoutManager else { return nil }
        return pictureFrame(glyph: layout.glyphIndexForCharacter(at: index))
    }

    private func onHandle(_ point: NSPoint, of picture: (index: Int, frame: NSRect)) -> Bool {
        NoteImageCell.handleRect(for: picture.frame).insetBy(dx: -4, dy: -4).contains(point)
    }

    private func setHovered(_ index: Int?) {
        guard index != hoveredPicture, let storage = textStorage else { return }
        for old in [hoveredPicture, index].compactMap({ $0 }) {
            NoteImages.cell(at: old, in: storage)?.showsHandle = old == index
            if let frame = pictureFrame(index: old) { setNeedsDisplay(frame.insetBy(dx: -2, dy: -2)) }
        }
        hoveredPicture = index
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        let point = convert(event.locationInWindow, from: nil)
        let found = picture(at: point)
        setHovered(found?.index)
        let overTable = table(at: point)
        setHoveredTable(overTable?.index)
        if let found, onHandle(point, of: found) { NSCursor.resizeLeftRight.set() }
        else if checkboxIndex(at: point) != nil || overTable != nil { NSCursor.pointingHand.set() }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        setHoveredTable(nil)
        if resizing == nil { setHovered(nil) }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let resizing, let storage = textStorage, let cell = NoteImages.cell(at: resizing.index, in: storage) else {
            super.mouseDragged(with: event)
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        let room = (textContainer?.size.width ?? bounds.width) - 12
        cell.preferredWidth = min(max(NoteImages.minWidth, resizing.startWidth + point.x - resizing.startX), room)
        layoutManager?.invalidateLayout(forCharacterRange: NSRange(location: resizing.index, length: 1), actualCharacterRange: nil)
        needsDisplay = true
        NSCursor.resizeLeftRight.set()
    }

    override func mouseUp(with event: NSEvent) {
        guard let resizing, let storage = textStorage else {
            super.mouseUp(with: event)
            return
        }
        self.resizing = nil
        let width = NoteImages.cell(at: resizing.index, in: storage)?.preferredWidth
        setPictureWidth(at: resizing.index, to: width.map { $0.rounded() })
    }

    /// Saves a picture's width (nil: back to its natural size).
    private func setPictureWidth(at index: Int, to width: CGFloat?) {
        guard let storage = textStorage, let cell = NoteImages.cell(at: index, in: storage) else { return }
        let range = NSRange(location: index, length: 1)
        guard shouldChangeText(in: range, replacementString: nil) else { return }
        if let width {
            storage.addAttribute(NoteImages.widthKey, value: width, range: range)
        } else {
            storage.removeAttribute(NoteImages.widthKey, range: range)
        }
        cell.preferredWidth = width
        layoutManager?.invalidateLayout(forCharacterRange: range, actualCharacterRange: nil)
        didChangeText()
        needsDisplay = true
    }

    // MARK: Right-click on a picture

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        if let found = table(at: point) {
            let menu = NSMenu()
            for (title, action) in [("Edit Table…", #selector(editTableFromMenu(_:))),
                                    ("Copy Table", #selector(copyTableWithValues(_:))),
                                    ("Copy as Markdown", #selector(copyTableFromMenu(_:))),
                                    ("Delete Table", #selector(deleteTableFromMenu(_:)))] {
                let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
                item.target = self
                item.representedObject = found.index
                menu.addItem(item)
            }
            return menu
        }
        guard let found = picture(at: point), let storage = textStorage,
              let file = NoteImages.file(at: found.index, in: storage) else { return super.menu(for: event) }
        let current = storage.attribute(NoteImages.widthKey, at: found.index, effectiveRange: nil) as? CGFloat

        let menu = NSMenu()
        let sizes: [(String, CGFloat?)] = [("Small", 240), ("Medium", 400), ("Large", 640),
                                           ("Fit Width", NoteImages.fullWidth), ("Original Size", nil)]
        for (title, width) in sizes {
            let item = NSMenuItem(title: title, action: #selector(choosePictureSize(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = PictureSizeChoice(index: found.index, width: width)
            item.state = current == width ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        if let url = imagesURL?.appendingPathComponent(file) {
            let open = NSMenuItem(title: "Open in Preview", action: #selector(openPicture(_:)), keyEquivalent: "")
            open.target = self
            open.representedObject = url
            menu.addItem(open)
            let reveal = NSMenuItem(title: "Show in Finder", action: #selector(revealPicture(_:)), keyEquivalent: "")
            reveal.target = self
            reveal.representedObject = url
            menu.addItem(reveal)
        }
        return menu
    }

    private final class PictureSizeChoice: NSObject {
        let index: Int
        let width: CGFloat?
        init(index: Int, width: CGFloat?) { self.index = index; self.width = width }
    }

    @objc private func choosePictureSize(_ sender: NSMenuItem) {
        guard let choice = sender.representedObject as? PictureSizeChoice else { return }
        setPictureWidth(at: choice.index, to: choice.width)
    }

    @objc private func openPicture(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL { NSWorkspace.shared.open(url) }
    }

    @objc private func revealPicture(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    // MARK: Formatting (Format menu and its shortcuts)

    /// Notes are Markdown, so formatting wraps the selection in markers, which the styler then
    /// shows as bold, highlighted and so on. Doing it again on formatted text takes the markers off.
    @objc func formatBold(_ sender: Any?) { toggleWrap("**") }
    @objc func formatItalic(_ sender: Any?) { toggleWrap("_") }
    @objc func formatHighlight(_ sender: Any?) { toggleWrap("==") }
    @objc func formatStrikethrough(_ sender: Any?) { toggleWrap("~~") }
    @objc func formatCode(_ sender: Any?) { toggleWrap("`") }

    // MARK: Tables

    private var hoveredTable: Int?

    /// Copying (⌘C, Cut, dragging text out) writes the note's own text, so tables come out as
    /// Markdown tables and pictures as their image lines. A selection that is just a table also gets
    /// an HTML table and tab-separated values, so it pastes as a table into other apps.
    override func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        guard let storage = textStorage, selectedRange().length > 0 else { return super.writeSelection(to: pboard, types: types) }
        let selected = storage.attributedSubstring(from: selectedRange())
        var hasTable = false
        selected.enumerateAttribute(NoteTables.sourceKey, in: NSRange(location: 0, length: selected.length)) { value, _, _ in
            if value != nil { hasTable = true }
        }
        var hasPicture = false
        selected.enumerateAttribute(NoteImages.fileKey, in: NSRange(location: 0, length: selected.length)) { value, _, _ in
            if value != nil { hasPicture = true }
        }
        guard hasTable || hasPicture else { return super.writeSelection(to: pboard, types: types) }

        let text = NoteImages.body(from: selected).trimmingCharacters(in: .newlines)
        if let table = NoteTable(markdown: text), NoteTable.block.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length))?.range.length == (text as NSString).length {
            table.copyToPasteboard(pboard)
        } else {
            pboard.clearContents()
            pboard.setString(text, forType: .string)
        }
        return true
    }

    /// The table under the pointer, if any.
    private func table(at point: NSPoint) -> (index: Int, frame: NSRect)? {
        guard let layout = layoutManager, let container = textContainer, let storage = textStorage else { return nil }
        let local = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        let glyph = layout.glyphIndex(for: local, in: container)
        let index = layout.characterIndexForGlyph(at: glyph)
        guard NoteTables.source(at: index, in: storage) != nil, let frame = pictureFrame(glyph: glyph),
              frame.contains(point) else { return nil }
        return (index, frame)
    }

    @objc private func copyTableWithValues(_ sender: NSMenuItem) {
        guard let index = sender.representedObject as? Int, let storage = textStorage,
              let source = NoteTables.source(at: index, in: storage), let table = NoteTable(markdown: source) else { return }
        table.copyToPasteboard()
    }

    private func setHoveredTable(_ index: Int?) {
        guard index != hoveredTable, let storage = textStorage else { return }
        for i in [hoveredTable, index].compactMap({ $0 }) where i < storage.length {
            let cell = (storage.attribute(.attachment, at: i, effectiveRange: nil) as? NSTextAttachment)?
                .attachmentCell as? NoteTableCell
            cell?.hovered = i == index
            if let frame = pictureFrame(index: i) { setNeedsDisplay(frame.insetBy(dx: -3, dy: -3)) }
        }
        hoveredTable = index
    }

    /// Format → Table… or /table: a new table, edited first and put in the note on Insert.
    @objc func insertTable(_ sender: Any?) {
        guard isEditable, let window else { return }
        let range = selectedRange()
        TableEditorSheet.edit(.starter, isNew: true, in: window) { [weak self] table in
            guard let self, let table else { return }
            self.window?.makeFirstResponder(self)
            self.placeTable(table, at: range)
        }
    }

    /// Puts a table on a line of its own.
    private func placeTable(_ table: NoteTable, at range: NSRange) {
        let s = string as NSString
        let text = NSMutableAttributedString()
        if range.location > 0, range.location <= s.length, s.character(at: range.location - 1) != 0x0A {
            text.append(NSAttributedString(string: "\n"))
        }
        text.append(NoteTables.attachment(for: table))
        let after = NSMaxRange(range)
        if after >= s.length || s.character(at: after) != 0x0A { text.append(NSAttributedString(string: "\n")) }
        replaceFormatted(range, with: text)
        setSelectedRange(NSRange(location: range.location + text.length, length: 0))
    }

    func editTable(at index: Int) {
        guard let storage = textStorage, let window, let source = NoteTables.source(at: index, in: storage),
              let table = NoteTable(markdown: source) else { return }
        TableEditorSheet.edit(table, isNew: false, in: window) { [weak self] result in
            guard let self, let storage = self.textStorage, NoteTables.source(at: index, in: storage) != nil else { return }
            let range = NSRange(location: index, length: 1)
            self.replaceFormatted(range, with: result.map(NoteTables.attachment) ?? NSAttributedString(string: ""))
            self.hoveredTable = nil
        }
    }

    @objc private func editTableFromMenu(_ sender: NSMenuItem) {
        if let index = sender.representedObject as? Int { editTable(at: index) }
    }

    @objc private func copyTableFromMenu(_ sender: NSMenuItem) {
        guard let index = sender.representedObject as? Int, let storage = textStorage,
              let source = NoteTables.source(at: index, in: storage) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(source, forType: .string)
    }

    @objc private func deleteTableFromMenu(_ sender: NSMenuItem) {
        guard let index = sender.representedObject as? Int, let storage = textStorage,
              NoteTables.source(at: index, in: storage) != nil else { return }
        replaceFormatted(NSRange(location: index, length: 1), with: NSAttributedString(string: ""))
        hoveredTable = nil
    }

    // MARK: Links

    /// ⌘K: turn the selection (or the word at the cursor) into a link, or change or remove the link
    /// the cursor is in. With nothing to link, inserts "[link](…)" with "link" selected to type over.
    @objc func formatLink(_ sender: Any?) {
        guard isEditable else { return }
        let s = string as NSString
        let caret = selectedRange()

        // Already in a link: change its address, or remove the link and keep the text.
        if let existing = NoteStyler.linkPattern.matches(in: string, range: NSRange(location: 0, length: s.length))
            .first(where: { NSLocationInRange(caret.location, $0.range) || NSEqualRanges(caret, $0.range) }) {
            let label = s.substring(with: existing.range(at: 1))
            let address = s.substring(with: existing.range(at: 2))
            switch askForAddress(current: address, linkText: label, editing: true) {
            case .address(let url):
                replaceFormatted(existing.range, with: NSAttributedString(string: "[\(label)](\(url))"))
            case .remove:
                replaceFormatted(existing.range, with: NSAttributedString(string: label))
                setSelectedRange(NSRange(location: existing.range.location, length: (label as NSString).length))
            case .cancel:
                break
            }
            return
        }

        var r = caret
        if r.length == 0 {
            let word = selectionRange(forProposedRange: r, granularity: .selectByWord)
            if word.length > 0, s.substring(with: word).rangeOfCharacter(from: .alphanumerics) != nil { r = word }
        }
        let selected = r.length > 0 ? s.substring(with: r) : ""
        guard !selected.contains("\n") else { NSSound.beep(); return }
        // Suggest the copied address, or the selection itself if it's an address.
        let suggestion = Self.webAddress(selected) ?? NSPasteboard.general.string(forType: .string).flatMap(Self.webAddress) ?? ""
        guard case .address(let url) = askForAddress(current: suggestion, linkText: selected, editing: false) else { return }
        if r.length > 0 {
            makeLink(r, url: url)
        } else {
            replaceFormatted(r, with: NSAttributedString(string: "[link](\(url))"))
            setSelectedRange(NSRange(location: r.location + 1, length: 4))
        }
    }

    private func makeLink(_ range: NSRange, url: String) {
        let label = (string as NSString).substring(with: range)
        replaceFormatted(range, with: NSAttributedString(string: "[\(label)](\(url))"))
        setSelectedRange(NSRange(location: range.location + (label as NSString).length + (url as NSString).length + 4,
                                 length: 0))
    }

    private enum LinkAnswer { case address(String), remove, cancel }

    private func askForAddress(current: String, linkText: String, editing: Bool) -> LinkAnswer {
        let alert = NSAlert()
        alert.messageText = editing ? "Edit Link" : "Add Link"
        alert.informativeText = linkText.isEmpty ? "Web address, or an email address:"
                                                 : "Link “\(linkText)” to this address:"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        field.stringValue = current
        field.placeholderString = "https://example.com"
        alert.accessoryView = field
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        if editing { alert.addButton(withTitle: "Remove Link") }
        alert.window.initialFirstResponder = field
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            guard let url = Self.webAddress(field.stringValue) else { NSSound.beep(); return .cancel }
            return .address(url)
        case .alertThirdButtonReturn:
            return .remove
        default:
            return .cancel
        }
    }

    /// Tidies a typed or copied address: adds https:// to "example.com" and mailto: to an email address.
    /// Nil if it doesn't look like an address.
    static func webAddress(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else { return nil }
        if t.range(of: #"^[a-zA-Z][a-zA-Z0-9+.-]*://\S+$"#, options: .regularExpression) != nil
            || t.lowercased().hasPrefix("mailto:") { return t }
        if t.range(of: #"^[^@/]+@[^@/]+\.[a-zA-Z]{2,}$"#, options: .regularExpression) != nil { return "mailto:" + t }
        if t.range(of: #"^[a-zA-Z0-9-]+(\.[a-zA-Z0-9-]+)*\.[a-zA-Z]{2,}(/\S*)?$"#, options: .regularExpression) != nil {
            return "https://" + t
        }
        return nil
    }

    private func toggleWrap(_ marker: String) {
        guard isEditable, let storage = textStorage else { return }
        let s = string as NSString
        let m = (marker as NSString).length
        var r = selectedRange()

        if r.length == 0 {
            // No selection: format the word at the cursor, or start an empty pair to type into.
            let word = selectionRange(forProposedRange: r, granularity: .selectByWord)
            if word.length > 0, s.substring(with: word).rangeOfCharacter(from: .alphanumerics) != nil {
                r = word
            } else {
                replaceFormatted(r, with: NSAttributedString(string: marker + marker))
                setSelectedRange(NSRange(location: r.location + m, length: 0))
                return
            }
        }
        // Leave spaces and line breaks at either end outside the markers.
        while r.length > 0, let scalar = UnicodeScalar(s.character(at: r.location)),
              CharacterSet.whitespacesAndNewlines.contains(scalar) {
            r = NSRange(location: r.location + 1, length: r.length - 1)
        }
        while r.length > 0, let scalar = UnicodeScalar(s.character(at: NSMaxRange(r) - 1)),
              CharacterSet.whitespacesAndNewlines.contains(scalar) {
            r.length -= 1
        }
        guard r.length > 0 else { return }

        func text(at location: Int, _ length: Int) -> String? {
            guard location >= 0, location + length <= s.length else { return nil }
            return s.substring(with: NSRange(location: location, length: length))
        }

        if text(at: r.location - m, m) == marker, text(at: NSMaxRange(r), m) == marker {
            // Markers just outside the selection: take them off.
            let inner = storage.attributedSubstring(from: r)
            replaceFormatted(NSRange(location: r.location - m, length: r.length + 2 * m), with: inner)
            setSelectedRange(NSRange(location: r.location - m, length: r.length))
        } else if r.length > 2 * m, text(at: r.location, m) == marker, text(at: NSMaxRange(r) - m, m) == marker {
            // Markers selected along with the text: take them off.
            let inner = storage.attributedSubstring(from: NSRange(location: r.location + m, length: r.length - 2 * m))
            replaceFormatted(r, with: inner)
            setSelectedRange(NSRange(location: r.location, length: inner.length))
        } else {
            let wrapped = NSMutableAttributedString(string: marker)
            wrapped.append(storage.attributedSubstring(from: r))
            wrapped.append(NSAttributedString(string: marker))
            replaceFormatted(r, with: wrapped)
            setSelectedRange(NSRange(location: r.location + m, length: r.length))
        }
    }

    /// Replaces text as one undoable edit, keeping any pictures inside it.
    private func replaceFormatted(_ range: NSRange, with text: NSAttributedString) {
        guard let storage = textStorage, shouldChangeText(in: range, replacementString: text.string) else { return }
        storage.replaceCharacters(in: range, with: text)
        didChangeText()
    }

    // MARK: Checkboxes

    /// The ☐ / ☑ characters stay in the text (that's what's saved) but are drawn invisibly;
    /// Doris draws its own box over each one: a rounded square, with a thin, sharp tick when done.
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        drawCheckboxes(in: dirtyRect)
    }

    static var checkboxSize: CGFloat { (NoteStyler.bodySize + 1).rounded() }

    private func drawCheckboxes(in dirtyRect: NSRect) {
        guard let layout = layoutManager, let container = textContainer else { return }
        let s = string as NSString
        guard s.length > 0 else { return }
        let origin = textContainerOrigin
        let visible = dirtyRect.offsetBy(dx: -origin.x, dy: -origin.y)
        let glyphs = layout.glyphRange(forBoundingRect: visible, in: container)
        let chars = layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let capHeight = NoteStyler.baseFont.capHeight
        let accent = Theme.nsAccent

        var index = chars.location
        while index < NSMaxRange(chars) {
            let lineRange = s.lineRange(for: NSRange(location: index, length: 0))
            defer { index = NSMaxRange(lineRange) }
            let c = s.character(at: lineRange.location)
            guard c == Self.unchecked || c == Self.checked else { continue }

            let glyph = layout.glyphIndexForCharacter(at: lineRange.location)
            let fragment = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let baseline = fragment.minY + layout.location(forGlyphAt: glyph).y
            let x = fragment.minX + layout.location(forGlyphAt: glyph).x
            let size = Self.checkboxSize
            // Centred on the text's capital letters, in a flipped view.
            let box = NSRect(x: origin.x + x + 1, y: origin.y + baseline - capHeight / 2 - size / 2,
                             width: size, height: size)
            let path = NSBezierPath(roundedRect: box.insetBy(dx: 0.6, dy: 0.6), xRadius: 4, yRadius: 4)
            path.lineWidth = 1.2

            if c == Self.checked {
                accent.withAlphaComponent(0.16).setFill()
                path.fill()
                accent.setStroke()
                path.stroke()
                let tick = NSBezierPath()
                tick.move(to: NSPoint(x: box.minX + size * 0.26, y: box.minY + size * 0.52))
                tick.line(to: NSPoint(x: box.minX + size * 0.43, y: box.minY + size * 0.69))
                tick.line(to: NSPoint(x: box.minX + size * 0.75, y: box.minY + size * 0.31))
                tick.lineWidth = 1.4
                tick.lineJoinStyle = .miter
                tick.lineCapStyle = .square
                accent.setStroke()
                tick.stroke()
            } else {
                NSColor.secondaryLabelColor.setStroke()
                path.stroke()
            }
        }
    }

    // MARK: Clicking

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        // Grabbing a picture's grip starts resizing it.
        if let found = picture(at: point), onHandle(point, of: found) {
            resizing = (found.index, point.x, found.frame.width)
            setHovered(found.index)
            return
        }
        if let found = table(at: point) {
            editTable(at: found.index)
            return
        }
        if event.clickCount == 2, let url = imageURL(at: point) {
            NSWorkspace.shared.open(url)
            return
        }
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

    /// The picture file under the pointer, if any.
    private func imageURL(at point: NSPoint) -> URL? {
        guard let layout = layoutManager, let container = textContainer, let storage = textStorage,
              let imagesURL else { return nil }
        let local = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        let glyph = layout.glyphIndex(for: local, in: container)
        let index = layout.characterIndexForGlyph(at: glyph)
        guard let file = NoteImages.file(at: index, in: storage) else { return nil }
        let rect = layout.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
        return rect.contains(local) ? imagesURL.appendingPathComponent(file) : nil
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
                .insetBy(dx: -6, dy: -4)
            if rect.contains(point) { return index }
        }
        return nil
    }
}

// MARK: - Coordinator

final class NoteEditorCoordinator: NSObject, NSTextViewDelegate {
    var parent: NoteTextView
    weak var textView: NSTextView?
    var focusToken = 0
    var fontSize = AppSettings.noteFontSize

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
        guard let textView, let storage = textView.textStorage else { return }
        parent.text = NoteImages.body(from: storage)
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
            SlashCommand(id: "check", title: "Checkbox List", subtitle: "☐ Tick items off; done ones are struck through",
                         symbol: "checklist",
                         keywords: ["checklist", "checkbox", "check", "box", "list", "tasks"]) { $0.setLinePrefix("☐ ") },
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
            SlashCommand(id: "table", title: "Table", subtitle: "Rows and columns, with sums and formulas",
                         symbol: "tablecells", keywords: ["table", "grid", "spreadsheet", "sum", "calc"]) {
                (($0.textView) as? NoteNSTextView)?.insertTable(nil)
            },
            SlashCommand(id: "link", title: "Link", subtitle: "[text](address) – or press ⌘K",
                         symbol: "link", keywords: ["link", "url", "hyperlink", "web"]) {
                (($0.textView) as? NoteNSTextView)?.formatLink(nil)
            },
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
    /// Body text size (Settings → General, 14 to start with), and the extra space between lines
    /// (on top of the font's own line height). Headings and code scale with the body size.
    static var bodySize: CGFloat { AppSettings.noteFontSize }
    static var lineSpacing: CGFloat { (bodySize * 0.36).rounded() }
    static var baseFont: NSFont { NSFont.systemFont(ofSize: bodySize) }
    /// The checkbox character itself is invisible (the text view draws the box over it), with extra
    /// spacing after it so the drawn box and a gap fit before the text.
    static var checkboxCharacter: [NSAttributedString.Key: Any] {
        let advance = ("☐" as NSString).size(withAttributes: [.font: baseFont]).width
        return [.foregroundColor: NSColor.clear, .strikethroughStyle: 0,
                .kern: max(0, NoteNSTextView.checkboxSize + 4 - advance)]
    }

    // Inline formatting, all within one line: **bold**, _italic_, ==highlight==, ~~strikethrough~~, `code`.
    private static let boldPattern = try! NSRegularExpression(pattern: #"\*\*(?=\S)(.+?)(?<=\S)\*\*"#)
    private static let italicPattern = try! NSRegularExpression(pattern: #"(?<![\w_])_(?=\S)(.+?)(?<=\S)_(?![\w_])"#)
    private static let highlightPattern = try! NSRegularExpression(pattern: #"==(?=\S)(.+?)(?<=\S)=="#)
    private static let strikePattern = try! NSRegularExpression(pattern: #"~~(?=\S)(.+?)(?<=\S)~~"#)
    private static let codePattern = try! NSRegularExpression(pattern: #"`([^`\n]+)`"#)
    /// [text](https://…): group 1 is the text, group 2 the address.
    static let linkPattern = try! NSRegularExpression(pattern: #"\[([^\]\n]+)\]\(([a-zA-Z][a-zA-Z0-9+.-]*:[^\s)]+)\)"#)
    /// A bare web address typed or pasted into the text.
    private static let bareURLPattern = try! NSRegularExpression(
        pattern: #"\bhttps?://[^\s<>()\[\]]+[^\s<>()\[\].,;:!?'"]"#)

    private static func applyInline(to storage: NSTextStorage, skipping codeLines: [NSRange]) {
        let full = NSRange(location: 0, length: storage.length)
        let text = storage.string
        let dim = NSColor.tertiaryLabelColor

        func each(_ pattern: NSRegularExpression, _ apply: (_ inner: NSRange) -> Void) {
            for match in pattern.matches(in: text, range: full)
            where !codeLines.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) {
                let inner = match.range(at: 1)
                apply(inner)
                // The markers themselves stay visible but faint.
                storage.addAttribute(.foregroundColor, value: dim,
                                     range: NSRange(location: match.range.location, length: inner.location - match.range.location))
                storage.addAttribute(.foregroundColor, value: dim,
                                     range: NSRange(location: NSMaxRange(inner), length: NSMaxRange(match.range) - NSMaxRange(inner)))
            }
        }
        func addTrait(_ trait: NSFontTraitMask, _ range: NSRange) {
            storage.enumerateAttribute(.font, in: range) { value, r, _ in
                let font = value as? NSFont ?? baseFont
                storage.addAttribute(.font, value: NSFontManager.shared.convert(font, toHaveTrait: trait), range: r)
            }
        }

        each(codePattern) { inner in
            storage.addAttributes([.font: NSFont.monospacedSystemFont(ofSize: bodySize - 1, weight: .regular),
                                   .backgroundColor: NSColor.labelColor.withAlphaComponent(0.08)], range: inner)
        }
        each(boldPattern) { addTrait(.boldFontMask, $0) }
        each(italicPattern) { addTrait(.italicFontMask, $0) }
        each(highlightPattern) { inner in
            storage.addAttribute(.backgroundColor, value: Theme.nsAccent.withAlphaComponent(0.3), range: inner)
        }
        each(strikePattern) { inner in
            storage.addAttributes([.strikethroughStyle: NSUnderlineStyle.single.rawValue,
                                   .foregroundColor: NSColor.secondaryLabelColor], range: inner)
        }

        // Links: the text is clickable; the brackets and the address stay visible but small and faint,
        // so they can still be clicked into and edited.
        // Code (fenced blocks and `inline`) is left as typed.
        let code = codeLines + codePattern.matches(in: text, range: full).map(\.range)
        var linked: [NSRange] = []
        for match in linkPattern.matches(in: text, range: full)
        where !code.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) {
            let label = match.range(at: 1), address = match.range(at: 2)
            linked.append(match.range)
            guard let url = URL(string: (text as NSString).substring(with: address)) else { continue }
            storage.addAttribute(.link, value: url, range: label)
            let markup: [NSAttributedString.Key: Any] = [.foregroundColor: dim,
                                                         .font: NSFont.systemFont(ofSize: max(bodySize - 3, 9))]
            storage.addAttributes(markup, range: NSRange(location: match.range.location, length: 1))
            storage.addAttributes(markup, range: NSRange(location: NSMaxRange(label),
                                                         length: NSMaxRange(match.range) - NSMaxRange(label)))
        }
        for match in bareURLPattern.matches(in: text, range: full)
        where !code.contains(where: { NSIntersectionRange($0, match.range).length > 0 })
            && !linked.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) {
            if let url = URL(string: (text as NSString).substring(with: match.range)) {
                storage.addAttribute(.link, value: url, range: match.range)
            }
        }
    }

    /// A picture's line: a little room above and below.
    static let pictureStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.paragraphSpacingBefore = 6
        style.paragraphSpacing = 6
        return style
    }()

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

        // Restyling resets every attribute, so note the pictures and tables first and put them back after.
        var pictures: [(NSRange, [NSAttributedString.Key: Any])] = []
        storage.enumerateAttribute(.attachment, in: full) { value, range, _ in
            guard value != nil else { return }
            for i in range.location..<NSMaxRange(range) {
                let attrs = storage.attributes(at: i, effectiveRange: nil)
                    .filter { [.attachment, NoteImages.fileKey, NoteImages.widthKey, NoteTables.sourceKey].contains($0.key) }
                pictures.append((NSRange(location: i, length: 1), attrs))
            }
        }

        storage.beginEditing()
        storage.setAttributes(base, range: full)
        for (range, attrs) in pictures {
            storage.addAttributes(attrs.merging([.paragraphStyle: pictureStyle]) { $1 }, range: range)
        }
        var inCode = false
        var codeLines: [NSRange] = []
        s.enumerateSubstrings(in: full, options: [.byLines, .substringNotRequired]) { _, line, _, _ in
            let text = s.substring(with: line)
            func style(_ attrs: [NSAttributedString.Key: Any], _ range: NSRange = line) {
                storage.addAttributes(attrs, range: range)
            }
            func dimPrefix(_ length: Int) {
                style([.foregroundColor: NSColor.tertiaryLabelColor], NSRange(location: line.location, length: length))
            }

            if text.hasPrefix("```") || inCode { codeLines.append(line) }
            if text.hasPrefix("```") {
                inCode.toggle()
                style([.font: NSFont.monospacedSystemFont(ofSize: bodySize - 1, weight: .regular),
                       .foregroundColor: NSColor.tertiaryLabelColor])
            } else if inCode {
                style([.font: NSFont.monospacedSystemFont(ofSize: bodySize - 1, weight: .regular)])
            } else if text.hasPrefix("# ") {
                style([.font: Theme.roundedFont(size: bodySize + 10, weight: .bold)]); dimPrefix(2)
            } else if text.hasPrefix("## ") {
                style([.font: Theme.roundedFont(size: bodySize + 5, weight: .bold)]); dimPrefix(3)
            } else if text.hasPrefix("### ") {
                style([.font: Theme.roundedFont(size: bodySize + 2, weight: .semibold),
                       .foregroundColor: Theme.nsAccent]); dimPrefix(4)
            } else if text.hasPrefix("> ") {
                style([.foregroundColor: NSColor.secondaryLabelColor,
                       .font: NSFontManager.shared.convert(baseFont, toHaveTrait: .italicFontMask)])
                dimPrefix(2)
            } else if text.hasPrefix("☑ ") {
                style([.foregroundColor: NSColor.secondaryLabelColor])
                // Struck through from the text itself, not the space after the box.
                style([.strikethroughStyle: NSUnderlineStyle.single.rawValue],
                      NSRange(location: line.location + 2, length: max(0, line.length - 2)))
                style(Self.checkboxCharacter, NSRange(location: line.location, length: 1))
            } else if text.hasPrefix("☐ ") {
                style(Self.checkboxCharacter, NSRange(location: line.location, length: 1))
            } else if text.hasPrefix("- ") {
                style([.foregroundColor: Theme.nsAccent], NSRange(location: line.location, length: 1))
            } else if text.hasPrefix("─") {
                style([.foregroundColor: NSColor.tertiaryLabelColor])
            }
        }
        applyInline(to: storage, skipping: codeLines)
        storage.endEditing()
        textView.typingAttributes = base
    }
}
