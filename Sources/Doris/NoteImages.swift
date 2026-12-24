import AppKit
import UniformTypeIdentifiers

/// Pictures in notes. A note stays plain text: an image is a line of its own, `![image](images/<file>)`,
/// and the file lives in the Images folder beside data.json. A chosen width goes after a "|" in the
/// brackets, as other Markdown note apps do: `![image|400](images/<file>)`, or `|full` to fill the note. In the editor that line is swapped for the
/// picture itself (one attachment character carrying the file name), and swapped back when saving.
enum NoteImages {
    /// Marks the attachment character with its file name, and its chosen width if any.
    static let fileKey = NSAttributedString.Key("DorisImageFile")
    static let widthKey = NSAttributedString.Key("DorisImageWidth")
    static let imageLine = try! NSRegularExpression(pattern: #"^!\[([^\]\n]*)\]\(images/([^)\s]+)\)$"#,
                                                    options: [.anchorsMatchLines])
    /// Smallest width a picture can be dragged to.
    static let minWidth: CGFloat = 60
    /// Stands for "as wide as the note".
    static let fullWidth = CGFloat.infinity
    /// Widest a picture is shown, and tallest, in points.
    static let maxWidth: CGFloat = 640
    static let maxHeight: CGFloat = 520

    static func markdown(for file: String, width: CGFloat?) -> String {
        guard let width else { return "![image](images/\(file))" }
        let size = width.isInfinite ? "full" : String(Int(width.rounded()))
        return "![image|\(size)](images/\(file))"
    }

    /// The width in an image line's brackets ("image|400" or "image|full"), if any.
    private static func width(fromAlt alt: String) -> CGFloat? {
        guard let bar = alt.lastIndex(of: "|") else { return nil }
        let value = alt[alt.index(after: bar)...].trimmingCharacters(in: .whitespaces).lowercased()
        if value == "full" { return fullWidth }
        guard let number = Double(value), number >= Double(minWidth) else { return nil }
        return CGFloat(number)
    }

    /// The editor's text for a note body: image lines become pictures.
    static func attributed(body: String, imagesURL: URL) -> NSMutableAttributedString {
        let result = NSMutableAttributedString(string: body)
        let ns = body as NSString
        let matches = imageLine.matches(in: body, range: NSRange(location: 0, length: ns.length))
        for match in matches.reversed() {
            let width = Self.width(fromAlt: ns.substring(with: match.range(at: 1)))
            let file = ns.substring(with: match.range(at: 2))
            result.replaceCharacters(in: match.range, with: picture(file: file, width: width, imagesURL: imagesURL))
        }
        NoteTables.replaceBlocks(in: result)
        return result
    }

    /// The note body for the editor's text: pictures become image lines again, and tables pipe tables.
    static func body(from text: NSAttributedString) -> String {
        let result = NSMutableString(string: text.string)
        var found: [(NSRange, String)] = []
        let full = NSRange(location: 0, length: text.length)
        text.enumerateAttribute(fileKey, in: full) { value, range, _ in
            guard let file = value as? String else { return }
            // One entry per picture, even if two sit side by side with the same file.
            for i in range.location..<NSMaxRange(range) {
                let width = text.attribute(widthKey, at: i, effectiveRange: nil) as? CGFloat
                found.append((NSRange(location: i, length: 1), markdown(for: file, width: width)))
            }
        }
        text.enumerateAttribute(NoteTables.sourceKey, in: full) { value, range, _ in
            guard value is String else { return }
            for i in range.location..<NSMaxRange(range) {
                if let source = text.attribute(NoteTables.sourceKey, at: i, effectiveRange: nil) as? String {
                    found.append((NSRange(location: i, length: 1), source))
                }
            }
        }
        for (range, replacement) in found.sorted(by: { $0.0.location > $1.0.location }) {
            result.replaceCharacters(in: range, with: replacement)
        }
        return result as String
    }

    /// One picture, as a single attachment character.
    static func picture(file: String, width: CGFloat? = nil, imagesURL: URL) -> NSAttributedString {
        let attachment = NSTextAttachment()
        let cell = NoteImageCell(image: NSImage(contentsOf: imagesURL.appendingPathComponent(file)))
        cell.preferredWidth = width
        attachment.attachmentCell = cell
        let text = NSMutableAttributedString(attachment: attachment)
        let range = NSRange(location: 0, length: text.length)
        text.addAttribute(fileKey, value: file, range: range)
        if let width { text.addAttribute(widthKey, value: width, range: range) }
        return text
    }

    static func cell(at index: Int, in text: NSAttributedString) -> NoteImageCell? {
        guard index >= 0, index < text.length else { return nil }
        return (text.attribute(.attachment, at: index, effectiveRange: nil) as? NSTextAttachment)?.attachmentCell as? NoteImageCell
    }

    /// The image file at a character, if there's a picture there.
    static func file(at index: Int, in text: NSAttributedString) -> String? {
        guard index >= 0, index < text.length else { return nil }
        return text.attribute(fileKey, at: index, effectiveRange: nil) as? String
    }

    // MARK: Reading a drop or the clipboard

    /// Image files on a pasteboard (dragged from Finder or the Desktop, or copied there).
    static func imageFileURLs(on pasteboard: NSPasteboard) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true,
            .urlReadingContentsConformToTypes: [UTType.image.identifier],
        ]
        return pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []
    }

    /// Promised image files, as the screenshot thumbnail and some apps offer when dragged.
    static func imagePromises(on pasteboard: NSPasteboard) -> [NSFilePromiseReceiver] {
        let receivers = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self], options: nil)
            as? [NSFilePromiseReceiver] ?? []
        return receivers.filter { receiver in
            receiver.fileTypes.contains { UTType($0)?.conforms(to: .image) ?? false }
        }
    }

    /// Raw image data, as when a screenshot is copied to the clipboard, saved as PNG.
    static func pngData(on pasteboard: NSPasteboard) -> Data? {
        if let png = pasteboard.data(forType: .png) { return png }
        guard let image = NSImage(pasteboard: pasteboard), let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }

    static func hasImage(on pasteboard: NSPasteboard) -> Bool {
        !imageFileURLs(on: pasteboard).isEmpty || !imagePromises(on: pasteboard).isEmpty
            || pasteboard.canReadItem(withDataConformingToTypes: [UTType.image.identifier])
    }
}

/// Draws a picture in the note, scaled down to fit the note's width, with rounded corners.
final class NoteImageCell: NSTextAttachmentCell {
    private let picture: NSImage?
    /// The width chosen for this picture (nil: natural size, capped; infinity: as wide as the note).
    var preferredWidth: CGFloat?
    /// Shows the resize grip in the bottom-right corner (while hovered or being resized).
    var showsHandle = false
    static let handleSize: CGFloat = 16

    var naturalWidth: CGFloat { picture?.size.width ?? 220 }

    init(image: NSImage?) {
        picture = image
        super.init(imageCell: image)
    }

    required init(coder: NSCoder) { fatalError("not used") }

    override func cellFrame(for textContainer: NSTextContainer, proposedLineFragment lineFrag: NSRect,
                            glyphPosition position: NSPoint, characterIndex charIndex: Int) -> NSRect {
        guard let size = picture?.size, size.width > 0, size.height > 0 else {
            return NSRect(x: 0, y: 0, width: 220, height: 44)
        }
        let room = max(40, lineFrag.width - 12)
        let width: CGFloat
        if let preferredWidth {
            // A chosen width: as asked, but never wider than the note.
            width = min(preferredWidth, room)
        } else {
            // Natural size, but within the default limits.
            width = min(size.width, room, NoteImages.maxWidth, NoteImages.maxHeight * size.width / size.height)
        }
        let height = size.height * width / size.width
        return NSRect(x: 0, y: 0, width: width.rounded(), height: height.rounded())
    }

    override func cellSize() -> NSSize { picture?.size ?? NSSize(width: 220, height: 44) }
    override func cellBaselineOffset() -> NSPoint { .zero }
    override func wantsToTrackMouse() -> Bool { false }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {
        let shape = NSBezierPath(roundedRect: cellFrame, xRadius: 8, yRadius: 8)
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        if let picture {
            picture.draw(in: cellFrame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
                         hints: [.interpolation: NSImageInterpolation.high])
        } else {
            NSColor.secondaryLabelColor.withAlphaComponent(0.12).setFill()
            shape.fill()
            let label = "Image missing" as NSString
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12),
                                                        .foregroundColor: NSColor.secondaryLabelColor]
            let size = label.size(withAttributes: attrs)
            label.draw(at: NSPoint(x: cellFrame.midX - size.width / 2, y: cellFrame.midY - size.height / 2),
                       withAttributes: attrs)
        }
        NSGraphicsContext.restoreGraphicsState()

        NSColor.white.withAlphaComponent(showsHandle ? 0.25 : 0.08).setStroke()
        let rim = NSBezierPath(roundedRect: cellFrame.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
        rim.lineWidth = 1
        rim.stroke()

        if showsHandle { drawHandle(in: Self.handleRect(for: cellFrame)) }
    }

    /// The grip's square in the bottom-right corner of a picture drawn at `frame` (flipped view).
    static func handleRect(for frame: NSRect) -> NSRect {
        NSRect(x: frame.maxX - handleSize - 4, y: frame.maxY - handleSize - 4, width: handleSize, height: handleSize)
    }

    /// A dark rounded square with two diagonal lines, like a window's resize corner.
    private func drawHandle(in rect: NSRect) {
        NSColor.black.withAlphaComponent(0.55).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4).fill()
        NSColor.white.withAlphaComponent(0.9).setStroke()
        for inset in [4.0, 8.0] as [CGFloat] {
            let line = NSBezierPath()
            line.move(to: NSPoint(x: rect.maxX - 3.5, y: rect.minY + inset))
            line.line(to: NSPoint(x: rect.minX + inset, y: rect.maxY - 3.5))
            line.lineWidth = 1.4
            line.lineCapStyle = .round
            line.stroke()
        }
    }
}
