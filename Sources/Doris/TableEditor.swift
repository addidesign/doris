import SwiftUI

/// Opens a table for editing in a sheet on the note's window.
enum TableEditorSheet {
    /// `done` gets the edited table, or nil if the table should be deleted. Cancel calls nothing.
    static func edit(_ table: NoteTable, isNew: Bool, in window: NSWindow, done: @escaping (NoteTable?) -> Void) {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 620, height: 420),
                            styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        panel.minSize = NSSize(width: 420, height: 300)
        let close: (NoteTable??) -> Void = { result in
            window.endSheet(panel)
            if let result { done(result) }
        }
        panel.contentView = NSHostingView(rootView: ThemedRoot {
            TableEditorView(table: table, isNew: isNew, close: close)
        })
        window.beginSheet(panel)
    }
}

private struct CellID: Hashable {
    let row: Int      // -1 is the header
    let column: Int
}

struct TableEditorView: View {
    @State var table: NoteTable
    let isNew: Bool
    /// nil: cancel. .some(nil): delete. .some(table): save.
    let close: (NoteTable??) -> Void
    @FocusState private var focused: CellID?
    /// The cell last typed in, for the Delete Row / Delete Column buttons (clicking a button
    /// can take the cursor out of the cell).
    @State private var lastFocused: CellID?
    @State private var copied = false

    private let cellWidth: CGFloat = 130

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(isNew ? "New Table" : "Edit Table")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                Spacer()
                Button { addRow() } label: { Label("Row", systemImage: "plus") }
                    .help("Add a row at the bottom")
                Button { addColumn() } label: { Label("Column", systemImage: "plus") }
                    .help("Add a column on the right")
                Button { addTotals() } label: { Label("Totals", systemImage: "sum") }
                    .help("Add a row that adds up each column of numbers")
                Divider().frame(height: 16)
                Button(role: .destructive) {
                    if let row = lastFocused?.row, row >= 0 { deleteRow(row) }
                } label: { Label("Row", systemImage: "minus") }
                    .disabled((lastFocused?.row ?? -1) < 0 || table.rows.isEmpty)
                    .help("Delete the row with the cursor in it")
                Button(role: .destructive) {
                    if let column = lastFocused?.column { deleteColumn(column) }
                } label: { Label("Column", systemImage: "minus") }
                    .disabled(lastFocused == nil || table.columnCount <= 1)
                    .help("Delete the column with the cursor in it")
            }
            .controlSize(.small)
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 10)

            ScrollView([.horizontal, .vertical]) {
                grid.padding(12)
            }
            .background(Theme.editor)

            Theme.hairline.frame(height: 1)
            Text("Start a cell with = to calculate. Use cells like B2, ranges like B1:B4, or a column letter for everything above in that column: =B1*C1  =SUM(B)  =AVERAGE(B1:B4)  Also MIN, MAX, COUNT, ROUND(x, 2), ABS.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

            HStack {
                if !isNew {
                    Button("Delete Table", role: .destructive) { close(.some(nil)) }
                }
                Button {
                    table.copyToPasteboard()
                    copied = true
                } label: {
                    Label(copied ? "Copied" : "Copy Table", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .help("Copy the table to paste into a spreadsheet, document, email or another note")
                Spacer()
                Button("Cancel") { close(nil) }
                    .keyboardShortcut(.cancelAction)
                Button(isNew ? "Insert" : "Done") { close(.some(table)) }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 14)
            .padding(.top, 4)
        }
        .frame(minWidth: 420, minHeight: 300)
        .background(Theme.list)
        .onAppear { focused = CellID(row: isNew ? -1 : 0, column: 0) }
        .onChange(of: focused) { if let cell = $0 { lastFocused = cell } }
        .onChange(of: table) { _ in copied = false }
    }

    private var grid: some View {
        let calculator = TableCalculator(table: table)
        return VStack(alignment: .leading, spacing: 4) {
            // Column letters, each with a menu.
            HStack(spacing: 4) {
                Color.clear.frame(width: 26, height: 1)
                ForEach(table.columnIndices, id: \.self) { c in
                    Menu {
                        Button("Insert Column Left") { insertColumn(at: c) }
                        Button("Insert Column Right") { insertColumn(at: c + 1) }
                        Divider()
                        Button("Delete Column", role: .destructive) { deleteColumn(c) }
                            .disabled(table.columnCount <= 1)
                    } label: {
                        Text(NoteTable.columnName(c))
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .frame(width: cellWidth - 22)
                    .help("Insert or delete columns")
                    deleteButton(help: "Delete column \(NoteTable.columnName(c))") { deleteColumn(c) }
                        .disabled(table.columnCount <= 1)
                        .frame(width: 18)
                }
            }
            // Header.
            HStack(spacing: 4) {
                Color.clear.frame(width: 26, height: 1)
                ForEach(table.columnIndices, id: \.self) { c in
                    cell(CellID(row: -1, column: c), text: headerBinding(c), display: c < table.columnCount ? table.header[c] : "",
                         header: true)
                }
            }
            // Rows.
            ForEach(table.rows.indices, id: \.self) { r in
                HStack(spacing: 4) {
                    Menu {
                        Button("Insert Row Above") { insertRow(at: r) }
                        Button("Insert Row Below") { insertRow(at: r + 1) }
                        Divider()
                        Button("Delete Row", role: .destructive) { deleteRow(r) }
                    } label: {
                        Text("\(r + 1)")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(width: 26)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .frame(width: 26)
                    ForEach(table.columnIndices, id: \.self) { c in
                        var calc = calculator
                        let shown = calc.display(row: r, column: c)
                        cell(CellID(row: r, column: c), text: binding(r, c), display: shown, header: false)
                    }
                    deleteButton(help: "Delete row \(r + 1)") { deleteRow(r) }
                }
            }
        }
    }

    /// A cell shows its result while you're elsewhere, and what you typed (the formula) while you're in it.
    /// The text field always holds what was typed; the result is drawn over it (hiding the formula)
    /// when the cell isn't being edited, so moving between cells can never save a result over a formula.
    private func cell(_ id: CellID, text: Binding<String>, display: String, header: Bool) -> some View {
        let isFormula = text.wrappedValue.hasPrefix("=")
        let editing = focused == id
        let showResult = isFormula && !editing
        return TextField(header ? "Heading" : "", text: text)
            .textFieldStyle(.plain)
            .font(.system(size: 12, weight: header ? .semibold : .regular, design: isFormula ? .monospaced : .default))
            .foregroundStyle(showResult ? AnyShapeStyle(Color.clear) : AnyShapeStyle(.primary))
            .overlay(alignment: .leading) {
                if showResult {
                    Text(display)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(display.hasPrefix("#") ? AnyShapeStyle(Color.orange) : AnyShapeStyle(Theme.accent))
                        .lineLimit(1)
                        .allowsHitTesting(false)
                        .help(text.wrappedValue)
                }
            }
            .focused($focused, equals: id)
            .onSubmit { moveDown(from: id) }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .frame(width: cellWidth)
            .background(header ? Theme.accent.opacity(0.14) : Theme.raised, in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5)
                .strokeBorder(editing ? Theme.accent : Theme.hairline, lineWidth: editing ? 1.5 : 1))
    }

    private func headerBinding(_ c: Int) -> Binding<String> {
        Binding(get: { c < table.columnCount ? table.header[c] : "" },
                set: { if c < table.columnCount { table.header[c] = $0 } })
    }

    private func binding(_ r: Int, _ c: Int) -> Binding<String> {
        Binding(get: { r < table.rows.count && c < table.columnCount ? table.rows[r][c] : "" },
                set: { if r < table.rows.count && c < table.columnCount { table.rows[r][c] = $0 } })
    }

    /// Return moves down a row, adding one at the bottom when needed.
    private func moveDown(from id: CellID) {
        let next = id.row + 1
        if next >= table.rows.count { addRow() }
        focused = CellID(row: next, column: id.column)
    }

    private func addRow() { insertRow(at: table.rows.count) }

    private func deleteRow(_ index: Int) {
        guard index >= 0, index < table.rows.count else { return }
        focused = nil
        table.rows.remove(at: index)
        lastFocused = nil
    }

    private func deleteButton(help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "minus.circle")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func insertRow(at index: Int) {
        table.rows.insert(Array(repeating: "", count: table.columnCount), at: min(index, table.rows.count))
    }

    private func addColumn() { insertColumn(at: table.columnCount) }

    private func insertColumn(at index: Int) {
        table.header.insert("", at: index)
        for r in table.rows.indices { table.rows[r].insert("", at: index) }
        focused = CellID(row: -1, column: index)
    }

    private func deleteColumn(_ index: Int) {
        guard table.columnCount > 1, index >= 0, index < table.columnCount else { return }
        focused = nil
        lastFocused = nil
        table.header.remove(at: index)
        for r in table.rows.indices { table.rows[r].remove(at: index) }
    }

    /// A row labelled "Total" with =SUM for each column that holds numbers.
    private func addTotals() {
        var calculator = TableCalculator(table: table)
        var row = Array(repeating: "", count: table.columnCount)
        for c in table.columnIndices {
            let hasNumbers = table.rows.indices.contains { r in
                !table.rows[r][c].hasPrefix("=") && calculator.value(row: r, column: c).isNumber
            }
            if hasNumbers { row[c] = "=SUM(\(NoteTable.columnName(c)))" }
        }
        if row[0].isEmpty { row[0] = "Total" }
        table.rows.append(row)
    }
}
