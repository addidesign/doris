import AppKit

// MARK: - The table

/// A table in a note. It's saved as a Markdown pipe table:
///
///     | Item | Cost |
///     | --- | --- |
///     | Paint | £24 |
///     | Total | =SUM(B) |
///
/// A cell starting with "=" is a formula; the note shows its result. Columns are A, B, C…
/// and rows count from 1 below the header, as in a spreadsheet.
struct NoteTable: Equatable {
    var header: [String]
    var rows: [[String]]

    var columnCount: Int { header.count }

    static let starter = NoteTable(header: ["Item", "Amount"], rows: [["", ""], ["", ""], ["", ""]])

    /// Lines that look like a pipe table: a header row, a --- row, then any number of rows.
    static let block = try! NSRegularExpression(
        pattern: #"^[ \t]*\|.*\|[ \t]*\n[ \t]*\|[ \t:|-]*-[ \t:|-]*\|[ \t]*(?:\n[ \t]*\|.*\|[ \t]*)*"#,
        options: [.anchorsMatchLines])

    init(header: [String], rows: [[String]]) {
        self.header = header
        self.rows = rows
        normalise()
    }

    init?(markdown: String) {
        let lines = markdown.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        guard lines.count >= 2 else { return nil }
        let cells = lines.map(Self.cells)
        header = cells[0]
        rows = Array(cells.dropFirst(2))
        normalise()
    }

    /// Every row the same width as the widest; at least one column.
    private mutating func normalise() {
        let width = max(1, ([header.count] + rows.map(\.count)).max() ?? 1)
        header += Array(repeating: "", count: width - header.count)
        rows = rows.map { $0 + Array(repeating: "", count: width - $0.count) }
    }

    /// The cells of one "| a | b |" line. "\|" is a literal bar inside a cell.
    private static func cells(_ line: String) -> [String] {
        var text = line.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("|") { text.removeFirst() }
        if text.hasSuffix("|") && !text.hasSuffix("\\|") { text.removeLast() }
        var result: [String] = []
        var current = ""
        var escaped = false
        for ch in text {
            if escaped { current.append(ch); escaped = false; continue }
            if ch == "\\" { escaped = true; continue }
            if ch == "|" { result.append(current.trimmingCharacters(in: .whitespaces)); current = ""; continue }
            current.append(ch)
        }
        result.append(current.trimmingCharacters(in: .whitespaces))
        return result
    }

    var markdown: String {
        func line(_ cells: [String]) -> String {
            "| " + cells.map { $0.replacingOccurrences(of: "|", with: "\\|")
                .replacingOccurrences(of: "\n", with: " ") }.joined(separator: " | ") + " |"
        }
        let separator = "| " + Array(repeating: "---", count: columnCount).joined(separator: " | ") + " |"
        return ([line(header), separator] + rows.map(line)).joined(separator: "\n")
    }

    static func columnName(_ index: Int) -> String {
        var n = index
        var name = ""
        repeat {
            name = String(UnicodeScalar(65 + n % 26)!) + name
            n = n / 26 - 1
        } while n >= 0
        return name
    }
}

// MARK: - Calculating

/// What a cell shows.
enum CellValue: Equatable {
    case text(String)
    case number(Double)
    case error(String)

    var isNumber: Bool { if case .number = self { return true } else { return false } }
}

/// Works out every cell: plain text and numbers as typed, formulas calculated.
/// Formulas: + - * / ^ and brackets, cells (B2), ranges (B1:B4), whole columns (B, meaning every
/// row of B except the formula's own), and SUM, AVERAGE, MIN, MAX, COUNT, ROUND, ABS.
struct TableCalculator {
    let table: NoteTable
    private var cache: [Int: CellValue] = [:]

    init(table: NoteTable) { self.table = table }

    /// The value of the cell at a data row (0-based) and column.
    mutating func value(row: Int, column: Int) -> CellValue {
        var visiting = Set<Int>()
        return value(row: row, column: column, visiting: &visiting)
    }

    /// The text a cell shows: a formula's result, formatted, with the column's currency sign.
    mutating func display(row: Int, column: Int) -> String {
        let raw = table.rows[row][column]
        switch value(row: row, column: column) {
        case .text(let text): return text
        case .error(let code): return code
        case .number(let n):
            guard raw.hasPrefix("=") else { return raw }
            return currency(for: raw, in: column) + Self.format(n)
        }
    }

    static func format(_ n: Double) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 2
        f.minimumFractionDigits = (n.rounded() == n) ? 0 : 2
        return f.string(from: NSNumber(value: n)) ?? String(n)
    }

    /// A column letter in a formula, alone (B) or in a cell (B2), but not inside a function name.
    private static let columnReference = try! NSRegularExpression(pattern: #"(?<![A-Z])([A-Z]{1,2})(?![A-Z(])"#)

    /// A currency sign for a formula's result: the one its own column's numbers use, or else the one
    /// used by a column the formula refers to (so =B1*C1 shows £ when C holds prices in £).
    private func currency(for formula: String, in column: Int, depth: Int = 0) -> String {
        let own = currency(in: column)
        guard own.isEmpty else { return own }
        // A column of formulas (like line totals) takes the sign its formulas would show.
        if depth == 0 {
            for row in table.rows {
                let cell = row[column].trimmingCharacters(in: .whitespaces)
                guard cell.hasPrefix("="), cell != formula else { continue }
                let found = currency(for: cell, in: column, depth: 1)
                if !found.isEmpty { return found }
            }
        }
        let upper = formula.uppercased() as NSString
        let references = Self.columnReference.matches(in: upper as String, range: NSRange(location: 0, length: upper.length))
        for match in references {
            let name = upper.substring(with: match.range(at: 1))
            let index = name.unicodeScalars.reduce(0) { $0 * 26 + Int($1.value) - 64 } - 1
            guard index >= 0, index < table.columnCount, index != column else { continue }
            let found = currency(in: index)
            if !found.isEmpty { return found }
        }
        return ""
    }

    /// A currency sign used by the column's typed numbers (e.g. £), so totals show it too.
    private func currency(in column: Int) -> String {
        for row in table.rows {
            let cell = row[column].trimmingCharacters(in: .whitespaces)
            if let first = cell.first, "£$€¥₹".contains(first), Self.number(cell) != nil { return String(first) }
        }
        return ""
    }

    private mutating func value(row: Int, column: Int, visiting: inout Set<Int>) -> CellValue {
        let key = row * 10_000 + column
        if let cached = cache[key] { return cached }
        guard row >= 0, row < table.rows.count, column >= 0, column < table.columnCount else { return .error("#REF") }
        let raw = table.rows[row][column].trimmingCharacters(in: .whitespaces)
        let result: CellValue
        if raw.hasPrefix("=") {
            guard !visiting.contains(key) else { return .error("#LOOP") }
            visiting.insert(key)
            var parser = FormulaParser(text: String(raw.dropFirst()), row: row)
            result = parser.parse(using: { r, c, visiting2 in self.value(row: r, column: c, visiting: &visiting2) },
                                  visiting: &visiting, table: table)
            visiting.remove(key)
        } else if let n = Self.number(raw) {
            result = .number(n)
        } else {
            result = .text(raw)
        }
        cache[key] = result
        return result
    }

    /// A typed number, allowing a currency sign, thousands commas and a trailing %.
    static func number(_ text: String) -> Double? {
        var t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return nil }
        var scale = 1.0
        if t.hasSuffix("%") { t.removeLast(); scale = 0.01 }
        var negative = false
        if t.hasPrefix("-") { negative = true; t.removeFirst() }
        if let first = t.first, "£$€¥₹".contains(first) { t.removeFirst() }
        t = t.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces)
        guard let n = Double(t) else { return nil }
        return (negative ? -n : n) * scale
    }
}

/// Reads one formula. Recursive descent over: expression → term (± term)*, term → power (×÷ power)*,
/// power → unary (^ power)?, unary → -unary | primary.
private struct FormulaParser {
    enum Token: Equatable { case number(Double), word(String), cell(Int, Int), op(Character) }
    typealias Lookup = (Int, Int, inout Set<Int>) -> CellValue
    struct Failure: Error { let code: String }

    private var tokens: [Token] = []
    private var position = 0
    private let row: Int
    private var tokenizeFailed = false

    init(text: String, row: Int) {
        self.row = row
        tokens = tokenize(text.uppercased())
    }

    mutating func parse(using lookup: Lookup, visiting: inout Set<Int>, table: NoteTable) -> CellValue {
        guard !tokenizeFailed, !tokens.isEmpty else { return .error("#ERR") }
        do {
            let values = try expression(lookup, &visiting, table)
            guard position == tokens.count, values.count == 1 else { return .error("#ERR") }
            return values[0].isFinite ? .number(values[0]) : .error("#DIV/0")
        } catch let failure as Failure {
            return .error(failure.code)
        } catch {
            return .error("#ERR")
        }
    }

    private mutating func tokenize(_ s: String) -> [Token] {
        var out: [Token] = []
        let chars = Array(s)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == " " { i += 1; continue }
            if c.isNumber || c == "." {
                var j = i
                // No thousands commas here: in a formula a comma separates a function's arguments.
                while j < chars.count, chars[j].isNumber || chars[j] == "." { j += 1 }
                var n = Double(String(chars[i..<j])) ?? .nan
                if j < chars.count, chars[j] == "%" { n /= 100; j += 1 }
                if n.isNaN { tokenizeFailed = true }
                out.append(.number(n)); i = j; continue
            }
            if c.isLetter {
                var j = i
                while j < chars.count, chars[j].isLetter { j += 1 }
                let letters = String(chars[i..<j])
                var k = j
                while k < chars.count, chars[k].isNumber { k += 1 }
                if k > j, let rowNumber = Int(String(chars[j..<k])) {
                    out.append(.cell(rowNumber - 1, Self.columnIndex(letters))); i = k; continue
                }
                out.append(.word(letters)); i = j; continue
            }
            if "+-*/^(),:".contains(c) { out.append(.op(c)); i += 1; continue }
            if "£$€¥₹".contains(c) { i += 1; continue }
            tokenizeFailed = true; i += 1
        }
        return out
    }

    private static func columnIndex(_ letters: String) -> Int {
        letters.unicodeScalars.reduce(0) { $0 * 26 + Int($1.value) - 64 } - 1
    }

    private var current: Token? { position < tokens.count ? tokens[position] : nil }

    private mutating func expect(_ op: Character) throws {
        guard current == .op(op) else { throw Failure(code: "#ERR") }
        position += 1
    }

    // Each level returns a list: one number normally, several for a range or column (only
    // functions accept those).
    private mutating func expression(_ lookup: Lookup, _ visiting: inout Set<Int>, _ table: NoteTable) throws -> [Double] {
        var left = try term(lookup, &visiting, table)
        while let token = current, token == .op("+") || token == .op("-") {
            position += 1
            let right = try term(lookup, &visiting, table)
            left = [try single(left) + (token == .op("+") ? 1 : -1) * single(right)]
        }
        return left
    }

    private mutating func term(_ lookup: Lookup, _ visiting: inout Set<Int>, _ table: NoteTable) throws -> [Double] {
        var left = try power(lookup, &visiting, table)
        while let token = current, token == .op("*") || token == .op("/") {
            position += 1
            let right = try power(lookup, &visiting, table)
            let a = try single(left), b = try single(right)
            if token == .op("/") && b == 0 { throw Failure(code: "#DIV/0") }
            left = [token == .op("*") ? a * b : a / b]
        }
        return left
    }

    private mutating func power(_ lookup: Lookup, _ visiting: inout Set<Int>, _ table: NoteTable) throws -> [Double] {
        let base = try unary(lookup, &visiting, table)
        if current == .op("^") {
            position += 1
            let exponent = try power(lookup, &visiting, table)
            return [pow(try single(base), try single(exponent))]
        }
        return base
    }

    private mutating func unary(_ lookup: Lookup, _ visiting: inout Set<Int>, _ table: NoteTable) throws -> [Double] {
        if current == .op("-") { position += 1; return [-(try single(try unary(lookup, &visiting, table)))] }
        if current == .op("+") { position += 1; return try unary(lookup, &visiting, table) }
        return try primary(lookup, &visiting, table)
    }

    private mutating func primary(_ lookup: Lookup, _ visiting: inout Set<Int>, _ table: NoteTable) throws -> [Double] {
        guard let token = current else { throw Failure(code: "#ERR") }
        position += 1
        switch token {
        case .number(let n):
            return [n]
        case .cell(let r, let c):
            if current == .op(":") {
                position += 1
                guard case .cell(let r2, let c2)? = current else { throw Failure(code: "#ERR") }
                position += 1
                var values: [Double] = []
                for rr in min(r, r2)...max(r, r2) {
                    for cc in min(c, c2)...max(c, c2) {
                        if case .number(let n) = try checked(lookup(rr, cc, &visiting)) { values.append(n) }
                    }
                }
                return values
            }
            switch try checked(lookup(r, c, &visiting)) {
            case .number(let n): return [n]
            case .text(let t) where t.isEmpty: return [0]
            default: throw Failure(code: "#VALUE")
            }
        case .op("("):
            let inner = try expression(lookup, &visiting, table)
            try expect(")")
            return inner
        case .word(let name):
            if current == .op("(") {
                position += 1
                var args: [Double] = []
                if current != .op(")") {
                    args += try argument(lookup, &visiting, table)
                    while current == .op(",") {
                        position += 1
                        args += try argument(lookup, &visiting, table)
                    }
                }
                try expect(")")
                return [try call(name, args)]
            }
            // A bare column letter: every row of that column above this one (so a totals row
            // adds up what's above it, and two totals rows don't count each other).
            let column = Self.columnIndex(name)
            guard column >= 0, column < table.columnCount, name.count <= 2 else { throw Failure(code: "#NAME") }
            var values: [Double] = []
            for r in table.rows.indices where r < row {
                if case .number(let n) = try checked(lookup(r, column, &visiting)) { values.append(n) }
            }
            return values
        default:
            throw Failure(code: "#ERR")
        }
    }

    private mutating func argument(_ lookup: Lookup, _ visiting: inout Set<Int>, _ table: NoteTable) throws -> [Double] {
        try expression(lookup, &visiting, table)
    }

    /// Passes an error in a referenced cell on to this one.
    private func checked(_ value: CellValue) throws -> CellValue {
        if case .error(let code) = value { throw Failure(code: code) }
        return value
    }

    private func single(_ values: [Double]) throws -> Double {
        guard values.count == 1 else { throw Failure(code: "#VALUE") }
        return values[0]
    }

    private func call(_ name: String, _ args: [Double]) throws -> Double {
        switch name {
        case "SUM", "TOTAL": return args.reduce(0, +)
        case "AVERAGE", "AVG", "MEAN":
            guard !args.isEmpty else { throw Failure(code: "#DIV/0") }
            return args.reduce(0, +) / Double(args.count)
        case "MIN": return args.min() ?? 0
        case "MAX": return args.max() ?? 0
        case "COUNT": return Double(args.count)
        case "PRODUCT": return args.reduce(1, *)
        case "ABS":
            guard args.count == 1 else { throw Failure(code: "#ERR") }
            return abs(args[0])
        case "ROUND":
            guard args.count == 1 || args.count == 2 else { throw Failure(code: "#ERR") }
            let places = args.count == 2 ? args[1] : 0
            let factor = pow(10, places)
            return (args[0] * factor).rounded() / factor
        default:
            throw Failure(code: "#NAME")
        }
    }
}

// MARK: - In the editor

/// In the editor a table is one attachment character carrying its Markdown, drawn as a grid.
enum NoteTables {
    static let sourceKey = NSAttributedString.Key("DorisTableSource")

    static func attachment(for table: NoteTable) -> NSAttributedString {
        let attachment = NSTextAttachment()
        attachment.attachmentCell = NoteTableCell(table: table)
        let text = NSMutableAttributedString(attachment: attachment)
        text.addAttribute(sourceKey, value: table.markdown, range: NSRange(location: 0, length: text.length))
        return text
    }

    /// Swaps each pipe table in the text for a drawn table.
    static func replaceBlocks(in text: NSMutableAttributedString) {
        let s = text.string
        for match in NoteTable.block.matches(in: s, range: NSRange(location: 0, length: (s as NSString).length)).reversed() {
            guard let table = NoteTable(markdown: (s as NSString).substring(with: match.range)) else { continue }
            text.replaceCharacters(in: match.range, with: attachment(for: table))
        }
    }

    static func source(at index: Int, in text: NSAttributedString) -> String? {
        guard index >= 0, index < text.length else { return nil }
        return text.attribute(sourceKey, at: index, effectiveRange: nil) as? String
    }
}

/// Draws a table: a header row, then the rows, with formulas shown as their results.
final class NoteTableCell: NSTextAttachmentCell {
    let table: NoteTable
    private let shown: [[String]]
    private let numeric: [[Bool]]
    private let formula: [[Bool]]
    var hovered = false

    private static let padding: CGFloat = 9
    private var bodyFont: NSFont { NSFont.systemFont(ofSize: max(NoteStyler.bodySize - 1, 10)) }
    private var headerFont: NSFont { NSFont.systemFont(ofSize: max(NoteStyler.bodySize - 1, 10), weight: .semibold) }
    private var rowHeight: CGFloat { (bodyFont.ascender - bodyFont.descender + bodyFont.leading + 12).rounded() }

    init(table: NoteTable) {
        self.table = table
        var calculator = TableCalculator(table: table)
        shown = table.rows.indices.map { r in table.columnIndices.map { calculator.display(row: r, column: $0) } }
        numeric = table.rows.indices.map { r in table.columnIndices.map { calculator.value(row: r, column: $0).isNumber } }
        formula = table.rows.map { $0.map { $0.trimmingCharacters(in: .whitespaces).hasPrefix("=") } }
        super.init(textCell: "")
    }

    required init(coder: NSCoder) { fatalError("not used") }

    private func naturalWidths() -> [CGFloat] {
        table.columnIndices.map { c in
            var widest = (table.header[c] as NSString).size(withAttributes: [.font: headerFont]).width
            for r in shown.indices {
                let f = formula[r][c] ? NSFont.systemFont(ofSize: bodyFont.pointSize, weight: .semibold) : bodyFont
                widest = max(widest, (shown[r][c] as NSString).size(withAttributes: [.font: f]).width + 1)
            }
            return min(max(widest + Self.padding * 2, 56), 280)
        }
    }

    private func widths(room: CGFloat) -> [CGFloat] {
        let natural = naturalWidths()
        let total = natural.reduce(0, +)
        guard total > room, total > 0 else { return natural }
        return natural.map { ($0 * room / total).rounded(.down) }
    }

    override func cellFrame(for textContainer: NSTextContainer, proposedLineFragment lineFrag: NSRect,
                            glyphPosition position: NSPoint, characterIndex charIndex: Int) -> NSRect {
        let width = widths(room: max(120, lineFrag.width - 12)).reduce(0, +)
        return NSRect(x: 0, y: 0, width: width, height: rowHeight * CGFloat(table.rows.count + 1) + 1)
    }

    override func cellSize() -> NSSize {
        NSSize(width: naturalWidths().reduce(0, +), height: rowHeight * CGFloat(table.rows.count + 1) + 1)
    }

    override func cellBaselineOffset() -> NSPoint { .zero }
    override func wantsToTrackMouse() -> Bool { false }

    override func draw(withFrame frame: NSRect, in controlView: NSView?) {
        let columnWidths = widths(room: frame.width)
        let outline = NSBezierPath(roundedRect: frame.insetBy(dx: 0.5, dy: 0.5), xRadius: 7, yRadius: 7)
        NSGraphicsContext.saveGraphicsState()
        outline.addClip()

        // Header band.
        Theme.nsAccent.withAlphaComponent(0.14).setFill()
        NSRect(x: frame.minX, y: frame.minY, width: frame.width, height: rowHeight).fill()
        // Faint stripes on every other row.
        NSColor.labelColor.withAlphaComponent(0.035).setFill()
        for r in table.rows.indices where r % 2 == 1 {
            NSRect(x: frame.minX, y: frame.minY + rowHeight * CGFloat(r + 1), width: frame.width, height: rowHeight).fill()
        }

        // Grid lines.
        let grid = NSBezierPath()
        for r in 1...max(1, table.rows.count) where r <= table.rows.count {
            let y = (frame.minY + rowHeight * CGFloat(r)).rounded() + 0.5
            grid.move(to: NSPoint(x: frame.minX, y: y)); grid.line(to: NSPoint(x: frame.maxX, y: y))
        }
        var x = frame.minX
        for w in columnWidths.dropLast() {
            x += w
            grid.move(to: NSPoint(x: x.rounded() + 0.5, y: frame.minY)); grid.line(to: NSPoint(x: x.rounded() + 0.5, y: frame.maxY))
        }
        NSColor.labelColor.withAlphaComponent(0.12).setStroke()
        grid.lineWidth = 1
        grid.stroke()

        // Text.
        let truncating = NSMutableParagraphStyle()
        truncating.lineBreakMode = .byTruncatingTail
        func drawText(_ text: String, _ attrs: [NSAttributedString.Key: Any], column c: Int, row r: Int, right: Bool) {
            let cellX = frame.minX + columnWidths[..<c].reduce(0, +)
            let rect = NSRect(x: cellX + Self.padding, y: frame.minY + rowHeight * CGFloat(r) + 6,
                              width: columnWidths[c] - Self.padding * 2, height: rowHeight - 8)
            let style = truncating.mutableCopy() as! NSMutableParagraphStyle
            style.alignment = right ? .right : .left
            var a = attrs
            a[.paragraphStyle] = style
            (text as NSString).draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: a)
        }
        for c in table.columnIndices {
            // Columns of numbers line up on the right (blank cells and errors don't count against that).
            let rightAlign = !shown.isEmpty
                && table.rows.indices.allSatisfy { numeric[$0][c] || shown[$0][c].isEmpty || (formula[$0][c] && shown[$0][c].hasPrefix("#")) }
                && table.rows.indices.contains { numeric[$0][c] }
            drawText(table.header[c], [.font: headerFont, .foregroundColor: NSColor.labelColor], column: c, row: 0, right: rightAlign)
            for r in shown.indices {
                let isError = shown[r][c].hasPrefix("#") && formula[r][c]
                let color: NSColor = isError ? .systemOrange : formula[r][c] ? Theme.nsAccent : .labelColor
                let f = formula[r][c] ? NSFont.systemFont(ofSize: bodyFont.pointSize, weight: .semibold) : bodyFont
                drawText(shown[r][c], [.font: f, .foregroundColor: color], column: c, row: r + 1, right: rightAlign)
            }
        }
        NSGraphicsContext.restoreGraphicsState()

        (hovered ? Theme.nsAccent.withAlphaComponent(0.7) : NSColor.labelColor.withAlphaComponent(0.18)).setStroke()
        outline.lineWidth = hovered ? 1.5 : 1
        outline.stroke()
    }
}

extension NoteTable {
    var columnIndices: Range<Int> { 0..<columnCount }

    /// Every cell as shown (formulas as their results), header first.
    var shownCells: [[String]] {
        var calculator = TableCalculator(table: self)
        return [header] + rows.indices.map { r in columnIndices.map { calculator.display(row: r, column: $0) } }
    }

    /// Tab-separated values, as spreadsheets paste them.
    var tabSeparated: String {
        shownCells.map { $0.map { $0.replacingOccurrences(of: "\t", with: " ") }.joined(separator: "\t") }
            .joined(separator: "\n")
    }

    /// An HTML table, as documents, email and spreadsheets paste them.
    var html: String {
        func escape(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
        }
        let cells = shownCells
        let head = "<tr>" + cells[0].map { "<th>\(escape($0))</th>" }.joined() + "</tr>"
        let body = cells.dropFirst().map { "<tr>" + $0.map { "<td>\(escape($0))</td>" }.joined() + "</tr>" }.joined()
        return "<table border=\"1\" cellspacing=\"0\" cellpadding=\"4\"><thead>\(head)</thead><tbody>\(body)</tbody></table>"
    }

    /// Puts the table on the clipboard: an HTML table and tab-separated values (with results) for
    /// other apps, and the Markdown (with formulas) as plain text, which Doris pastes back as a table.
    func copyToPasteboard(_ pasteboard: NSPasteboard = .general) {
        pasteboard.clearContents()
        pasteboard.declareTypes([.string, .html, .tabularText], owner: nil)
        pasteboard.setString(markdown, forType: .string)
        pasteboard.setString(html, forType: .html)
        pasteboard.setString(tabSeparated, forType: .tabularText)
    }
}
