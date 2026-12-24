import Foundation
import Combine
import SwiftUI

// MARK: - Data types

/// A folder ("directory") that can hold to-dos, notes and other folders. Shared by both tabs.
struct Folder: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var parentID: UUID?
}

enum TagColor: String, Codable, CaseIterable {
    case red, orange, yellow, green, mint, blue, purple, pink, gray

    var color: Color {
        switch self {
        case .red: return .red
        case .orange: return .orange
        case .yellow: return .yellow
        case .green: return .green
        case .mint: return .mint
        case .blue: return .blue
        case .purple: return .purple
        case .pink: return .pink
        case .gray: return .gray
        }
    }
}

/// A colored label. An item can have any number of labels. Shared by both tabs.
struct Tag: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var color: TagColor = .blue
}

/// Anything that can sit in a folder and carry labels.
protocol Filable {
    var folderID: UUID? { get }
    var tagIDs: [UUID] { get }
}

struct TodoItem: Identifiable, Codable, Equatable, Filable {
    var id = UUID()
    var title: String
    var done = false
    var createdAt = Date()
    var completedAt: Date?
    var folderID: UUID?
    var tagIDs: [UUID] = []
    /// The board column it was last in before Complete. Ticking it done shows it as Complete;
    /// unticking puts it back here.
    var status: TodoStage = .backlog

    /// Which board column it's in.
    var stage: TodoStage { done ? .complete : (status == .complete ? .backlog : status) }
}

/// The columns of the board, left to right.
enum TodoStage: String, Codable, CaseIterable, Identifiable {
    case backlog, blocked, inProgress, testing, complete

    var id: String { rawValue }

    var title: String {
        switch self {
        case .backlog: return "Backlog"
        case .blocked: return "Blocked"
        case .inProgress: return "In Progress"
        case .testing: return "Testing"
        case .complete: return "Complete"
        }
    }

    var symbol: String {
        switch self {
        case .backlog: return "tray"
        case .blocked: return "exclamationmark.octagon"
        case .inProgress: return "bolt"
        case .testing: return "testtube.2"
        case .complete: return "checkmark.seal"
        }
    }
}

struct Note: Identifiable, Codable, Equatable, Filable {
    var id = UUID()
    var body: String = ""
    var createdAt = Date()
    var updatedAt = Date()
    var folderID: UUID?
    var tagIDs: [UUID] = []
    /// The title typed in the note's header. Empty: the note is named after its first line.
    var ownTitle: String = ""

    /// How many characters of the first line name a note that has no title of its own.
    static let fallbackTitleLength = 15

    private var lines: [String] {
        body.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("![") }
    }

    var hasOwnTitle: Bool { !ownTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// The first line in full, without Markdown-style markers such as "# " or "- ".
    var firstLine: String? {
        guard let first = lines.first else { return nil }
        let bare = Self.plain(first)
        return bare.isEmpty ? first : bare
    }

    /// A line without its Markdown: list and heading markers, **bold**, ==highlight==, ~~strike~~, `code`.
    static func plain(_ line: String) -> String {
        line.replacingOccurrences(of: #"^(#{1,3}|>|-|☐|☑)\s+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\[([^\]\n]+)\]\([^)\s]+\)"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"\*\*|==|~~|`"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    /// The note's name: its own title, or else the first 15 characters of its first line.
    var title: String {
        if hasOwnTitle { return ownTitle.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let first = firstLine else { return "New Note" }
        guard first.count > Self.fallbackTitleLength else { return first }
        return String(first.prefix(Self.fallbackTitleLength)).trimmingCharacters(in: .whitespaces) + "…"
    }

    /// A line of the text under the title (the first line, when the title came from it, is skipped).
    var preview: String {
        let rest = hasOwnTitle ? Array(lines) : Array(lines.dropFirst())
        return rest.lazy.map(Self.plain).first { !$0.isEmpty } ?? "No additional text"
    }
}

// Files written by version 1 have no folder or label fields, so those are read as optional.
extension TodoItem {
    private enum CodingKeys: String, CodingKey { case id, title, done, createdAt, completedAt, folderID, tagIDs, status }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        done = try c.decodeIfPresent(Bool.self, forKey: .done) ?? false
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        completedAt = try c.decodeIfPresent(Date.self, forKey: .completedAt)
        folderID = try c.decodeIfPresent(UUID.self, forKey: .folderID)
        tagIDs = try c.decodeIfPresent([UUID].self, forKey: .tagIDs) ?? []
        status = (try? c.decodeIfPresent(TodoStage.self, forKey: .status)) ?? .backlog
    }
}

extension Note {
    private enum CodingKeys: String, CodingKey {
        case id, body, createdAt, updatedAt, folderID, tagIDs
        case ownTitle = "title"
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        body = try c.decodeIfPresent(String.self, forKey: .body) ?? ""
        ownTitle = try c.decodeIfPresent(String.self, forKey: .ownTitle) ?? ""
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
        folderID = try c.decodeIfPresent(UUID.self, forKey: .folderID)
        tagIDs = try c.decodeIfPresent([UUID].self, forKey: .tagIDs) ?? []
    }
}

/// An item in the Bin, with when it was deleted.
struct Binned<T: Codable & Identifiable>: Codable, Identifiable {
    var item: T
    var deletedAt: Date
    var id: T.ID { item.id }
}

private struct SaveFile: Codable {
    static let currentVersion = 3
    var version: Int?
    var todos: [TodoItem]
    var notes: [Note]
    var folders: [Folder]?
    var tags: [Tag]?
    var binTodos: [Binned<TodoItem>]?
    var binNotes: [Binned<Note>]?
}

// MARK: - Filtering and grouping

/// What the sidebar has selected.
enum Filter: Hashable {
    case all
    case unfiled
    case folder(UUID)
    case tag(UUID)
    case bin

    var storageKey: String {
        switch self {
        case .all: return "all"
        case .unfiled: return "unfiled"
        case .bin: return "bin"
        case .folder(let id): return "folder:\(id.uuidString)"
        case .tag(let id): return "tag:\(id.uuidString)"
        }
    }

    init(storageKey: String) {
        let parts = storageKey.split(separator: ":", maxSplits: 1).map(String.init)
        switch (parts.first, parts.count > 1 ? UUID(uuidString: parts[1]) : nil) {
        case ("unfiled", _): self = .unfiled
        case ("bin", _): self = .bin
        case ("folder", let id?): self = .folder(id)
        case ("tag", let id?): self = .tag(id)
        default: self = .all
        }
    }
}

enum Grouping: String, CaseIterable {
    case folder, label, none

    var title: String {
        switch self {
        case .folder: return "Folder"
        case .label: return "Label"
        case .none: return "Nothing"
        }
    }
}

struct ItemSection<T: Identifiable>: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let color: Color?
    let items: [T]
}

/// Points at one to-do or note, so menus can work on either.
enum ItemRef: Hashable {
    case todo(UUID)
    case note(UUID)
}

struct FolderNode: Identifiable {
    let folder: Folder
    let children: [FolderNode]?
    var id: UUID { folder.id }
}

// MARK: - Store

/// Holds all data, persisted as JSON in ~/Library/Application Support/Doris/data.json
/// (set DORIS_DATA_DIR to use another folder).
final class Store: ObservableObject {
    @Published var todos: [TodoItem] = []
    @Published var notes: [Note] = []
    @Published var folders: [Folder] = []
    @Published var tags: [Tag] = []
    @Published var binTodos: [Binned<TodoItem>] = []
    @Published var binNotes: [Binned<Note>] = []

    private let fileURL: URL
    private var saveSubscription: AnyCancellable?

    static let inboxName = "Inbox"

    init() {
        let dir: URL
        if let custom = ProcessInfo.processInfo.environment["DORIS_DATA_DIR"], !custom.isEmpty {
            dir = URL(fileURLWithPath: custom, isDirectory: true)
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            dir = support.appendingPathComponent("Doris", isDirectory: true)
            Self.copyDataFromTodoYeah(support: support, to: dir)
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("data.json")
        load()

        // Save shortly after any change.
        let changes: [AnyPublisher<Void, Never>] = [
            $todos.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            $notes.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            $folders.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            $tags.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            $binTodos.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            $binNotes.dropFirst().map { _ in () }.eraseToAnyPublisher(),
        ]
        saveSubscription = Publishers.MergeMany(changes)
            .debounce(for: .milliseconds(400), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.saveNow() }
    }

    // MARK: Persistence

    /// The app used to be called Todo Yeah. On first launch as Doris, copy its data across.
    /// It's a copy, so the old folder stays as a backup.
    private static func copyDataFromTodoYeah(support: URL, to dir: URL) {
        let fm = FileManager.default
        let newFile = dir.appendingPathComponent("data.json")
        let oldFile = support.appendingPathComponent("TodoYeah/data.json")
        guard !fm.fileExists(atPath: newFile.path), fm.fileExists(atPath: oldFile.path) else { return }
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try fm.copyItem(at: oldFile, to: newFile)
        } catch {
            NSLog("Doris: could not copy data from TodoYeah: \(error)")
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        do {
            let file = try Self.decode(data)
            apply(file)
            backUpIfNeeded()
            if (file.version ?? 1) < SaveFile.currentVersion { saveNow() }
        } catch {
            // Keep the unreadable file instead of overwriting it.
            let stamp = Int(Date().timeIntervalSince1970)
            let backup = fileURL.deletingLastPathComponent().appendingPathComponent("data.unreadable-\(stamp).json")
            try? FileManager.default.moveItem(at: fileURL, to: backup)
            NSLog("Doris: could not read data.json (\(error)); moved to \(backup.path)")
        }
    }

    private static func decode(_ data: Data) throws -> SaveFile {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(SaveFile.self, from: data)
    }

    private func apply(_ file: SaveFile) {
        todos = file.todos
        notes = file.notes
        folders = file.folders ?? []
        // Folders used to be listed A–Z; now they keep the order they're dragged into.
        // The first time, put them in A–Z order so nothing moves.
        let orderKey = "foldersInManualOrder"
        if !UserDefaults.standard.bool(forKey: orderKey) {
            folders.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            UserDefaults.standard.set(true, forKey: orderKey)
        }
        tags = file.tags ?? []
        binTodos = file.binTodos ?? []
        binNotes = file.binNotes ?? []
    }

    func saveNow() {
        backUpIfNeeded()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            let file = SaveFile(version: SaveFile.currentVersion, todos: todos, notes: notes, folders: folders, tags: tags,
                                binTodos: binTodos, binNotes: binNotes)
            try encoder.encode(file).write(to: fileURL, options: .atomic)
        } catch {
            NSLog("Doris: save failed: \(error)")
        }
    }

    // MARK: Images

    /// Pictures in notes, one file each. Never deleted automatically, so restoring a backup
    /// or undoing a deletion always finds its pictures.
    var imagesURL: URL { fileURL.deletingLastPathComponent().appendingPathComponent("Images", isDirectory: true) }

    /// Copies an image file into Images. Returns its new file name.
    func saveImage(copying url: URL) -> String? {
        let ext = url.pathExtension.isEmpty ? "png" : url.pathExtension.lowercased()
        let name = "\(UUID().uuidString).\(ext)"
        do {
            try FileManager.default.createDirectory(at: imagesURL, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: url, to: imagesURL.appendingPathComponent(name))
            return name
        } catch {
            NSLog("Doris: could not copy image \(url.path): \(error)")
            return nil
        }
    }

    /// Saves PNG data (e.g. a pasted screenshot) into Images. Returns its file name.
    func saveImage(png: Data) -> String? {
        let name = "\(UUID().uuidString).png"
        do {
            try FileManager.default.createDirectory(at: imagesURL, withIntermediateDirectories: true)
            try png.write(to: imagesURL.appendingPathComponent(name), options: .atomic)
            return name
        } catch {
            NSLog("Doris: could not save image: \(error)")
            return nil
        }
    }

    // MARK: Backups

    /// Daily copies of data.json, named data-YYYY-MM-DD.json.
    var backupsURL: URL { fileURL.deletingLastPathComponent().appendingPathComponent("Backups", isDirectory: true) }
    static let dailyBackupsToKeep = 14
    private var lastBackupDay: String?

    /// Once a day, before the day's first save, copies data.json into Backups, so each backup is
    /// how things stood at the start of that day. Only the last `dailyBackupsToKeep` days are kept.
    private func backUpIfNeeded() {
        let day = Self.stamp(Date(), format: "yyyy-MM-dd")
        guard lastBackupDay != day else { return }
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path) else { return }
        let target = backupsURL.appendingPathComponent("data-\(day).json")
        do {
            try fm.createDirectory(at: backupsURL, withIntermediateDirectories: true)
            if !fm.fileExists(atPath: target.path) { try fm.copyItem(at: fileURL, to: target) }
            lastBackupDay = day
        } catch {
            NSLog("Doris: daily backup failed: \(error)")
            return
        }
        pruneDailyBackups()
    }

    private func pruneDailyBackups() {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: backupsURL.path) else { return }
        // Only the dated daily files; copies made before a restore are left alone.
        let daily = names.filter { $0.range(of: #"^data-\d{4}-\d{2}-\d{2}\.json$"#, options: .regularExpression) != nil }
            .sorted()
        for name in daily.dropLast(Self.dailyBackupsToKeep) {
            try? fm.removeItem(at: backupsURL.appendingPathComponent(name))
        }
    }

    /// Replaces everything with the contents of a backup. The current data is copied into
    /// Backups first (data-before-restore-….json), so a restore can itself be undone.
    func restore(from url: URL) throws {
        let file = try Self.decode(Data(contentsOf: url))
        let fm = FileManager.default
        if fm.fileExists(atPath: fileURL.path) {
            try fm.createDirectory(at: backupsURL, withIntermediateDirectories: true)
            let stamp = Self.stamp(Date(), format: "yyyy-MM-dd-HHmmss")
            try fm.copyItem(at: fileURL, to: backupsURL.appendingPathComponent("data-before-restore-\(stamp).json"))
        }
        apply(file)
        saveNow()
    }

    private static func stamp(_ date: Date, format: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter.string(from: date)
    }

    // MARK: Folders

    func folder(_ id: UUID?) -> Folder? {
        guard let id else { return nil }
        return folders.first { $0.id == id }
    }

    /// Subfolders in the order they were dragged into (new folders go at the bottom).
    func childFolders(of parentID: UUID?) -> [Folder] {
        folders.filter { $0.parentID == parentID }
    }

    func folderTree(parentID: UUID? = nil) -> [FolderNode] {
        childFolders(of: parentID).map { folder in
            let children = folderTree(parentID: folder.id)
            return FolderNode(folder: folder, children: children.isEmpty ? nil : children)
        }
    }

    /// Every folder in tree order, with its nesting depth (for menus).
    func flattenedFolders(parentID: UUID? = nil, depth: Int = 0) -> [(folder: Folder, depth: Int)] {
        childFolders(of: parentID).flatMap { folder in
            [(folder, depth)] + flattenedFolders(parentID: folder.id, depth: depth + 1)
        }
    }

    /// The folder and everything nested inside it.
    func folderAndDescendants(_ id: UUID) -> Set<UUID> {
        var result: Set<UUID> = [id]
        var queue = [id]
        while let current = queue.popLast() {
            for child in folders where child.parentID == current && !result.contains(child.id) {
                result.insert(child.id)
                queue.append(child.id)
            }
        }
        return result
    }

    /// "Work › Client A", or "Inbox" for items with no folder.
    func folderPath(_ id: UUID?) -> String {
        var names: [String] = []
        var current = folder(id)
        var seen = Set<UUID>()
        while let f = current, !seen.contains(f.id) {
            seen.insert(f.id)
            names.insert(f.name, at: 0)
            current = folder(f.parentID)
        }
        return names.isEmpty ? Self.inboxName : names.joined(separator: " › ")
    }

    @discardableResult
    func addFolder(_ name: String, parentID: UUID?) -> UUID {
        let folder = Folder(name: name.trimmingCharacters(in: .whitespacesAndNewlines), parentID: parentID)
        folders.append(folder)
        return folder.id
    }

    func renameFolder(_ id: UUID, to name: String) {
        guard let i = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[i].name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func canMoveFolder(_ id: UUID, into parentID: UUID?) -> Bool {
        guard let parentID else { return true }
        return !folderAndDescendants(id).contains(parentID)
    }

    /// Puts a folder inside another one (nil = top level), at the bottom of its new parent.
    func moveFolder(_ id: UUID, into parentID: UUID?) {
        guard canMoveFolder(id, into: parentID),
              let i = folders.firstIndex(where: { $0.id == id }), folders[i].parentID != parentID else { return }
        var folder = folders.remove(at: i)
        folder.parentID = parentID
        folders.append(folder)
    }

    /// Puts a folder just above or below another one, alongside it (dragging in the sidebar).
    func placeFolder(_ id: UUID, beside target: UUID, after: Bool) {
        guard id != target, let parentID = folder(target).map({ $0.parentID }),
              canMoveFolder(id, into: parentID),
              let i = folders.firstIndex(where: { $0.id == id }) else { return }
        var folder = folders.remove(at: i)
        folder.parentID = parentID
        guard let t = folders.firstIndex(where: { $0.id == target }) else { folders.insert(folder, at: i); return }
        folders.insert(folder, at: after ? t + 1 : t)
    }

    /// What deleting a folder takes with it: its subfolders (at every level), and the to-dos
    /// (open and done) and notes inside the folder or any of them.
    func folderContents(_ id: UUID) -> (subfolders: Int, todos: Int, notes: Int) {
        let all = folderAndDescendants(id)
        let inside: (UUID?) -> Bool = { $0.map(all.contains) ?? false }
        return (all.count - 1, todos.filter { inside($0.folderID) }.count, notes.filter { inside($0.folderID) }.count)
    }

    /// Deletes a folder with everything in it. Its subfolders go too; every to-do and note inside
    /// moves to the Bin, from where it can be restored (to the Inbox, as its folder is gone).
    func deleteFolder(_ id: UUID) {
        let doomed = folderAndDescendants(id)
        let inside: (UUID?) -> Bool = { $0.map(doomed.contains) ?? false }
        let now = Date()
        binTodos.insert(contentsOf: todos.filter { inside($0.folderID) }.map { Binned(item: $0, deletedAt: now) }, at: 0)
        binNotes.insert(contentsOf: notes.filter { inside($0.folderID) }.map { Binned(item: $0, deletedAt: now) }, at: 0)
        todos.removeAll { inside($0.folderID) }
        notes.removeAll { inside($0.folderID) }
        folders.removeAll { doomed.contains($0.id) }
    }

    // MARK: Labels

    var sortedTags: [Tag] {
        tags.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func tag(_ id: UUID) -> Tag? { tags.first { $0.id == id } }

    /// Labels in display order, skipping any that no longer exist.
    func tags(for ids: [UUID]) -> [Tag] {
        sortedTags.filter { ids.contains($0.id) }
    }

    @discardableResult
    func addTag(_ name: String, color: TagColor) -> UUID {
        let tag = Tag(name: name.trimmingCharacters(in: .whitespacesAndNewlines), color: color)
        tags.append(tag)
        return tag.id
    }

    func updateTag(_ id: UUID, name: String, color: TagColor) {
        guard let i = tags.firstIndex(where: { $0.id == id }) else { return }
        tags[i].name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        tags[i].color = color
    }

    func deleteTag(_ id: UUID) {
        for i in todos.indices where todos[i].tagIDs.contains(id) { todos[i].tagIDs.removeAll { $0 == id } }
        for i in notes.indices where notes[i].tagIDs.contains(id) { notes[i].tagIDs.removeAll { $0 == id } }
        tags.removeAll { $0.id == id }
    }

    // MARK: Items in folders / with labels

    func folderID(of ref: ItemRef) -> UUID? {
        switch ref {
        case .todo(let id): return todos.first { $0.id == id }?.folderID
        case .note(let id): return notes.first { $0.id == id }?.folderID
        }
    }

    func tagIDs(of ref: ItemRef) -> [UUID] {
        switch ref {
        case .todo(let id): return todos.first { $0.id == id }?.tagIDs ?? []
        case .note(let id): return notes.first { $0.id == id }?.tagIDs ?? []
        }
    }

    func setFolder(_ ref: ItemRef, to folderID: UUID?) {
        switch ref {
        case .todo(let id):
            if let i = todos.firstIndex(where: { $0.id == id }) { todos[i].folderID = folderID }
        case .note(let id):
            if let i = notes.firstIndex(where: { $0.id == id }) { notes[i].folderID = folderID }
        }
    }

    func toggleTag(_ ref: ItemRef, _ tagID: UUID) {
        func flip(_ ids: inout [UUID]) {
            if ids.contains(tagID) { ids.removeAll { $0 == tagID } } else { ids.append(tagID) }
        }
        switch ref {
        case .todo(let id):
            if let i = todos.firstIndex(where: { $0.id == id }) { flip(&todos[i].tagIDs) }
        case .note(let id):
            if let i = notes.firstIndex(where: { $0.id == id }) { flip(&notes[i].tagIDs) }
        }
    }

    func filtered<T: Filable>(_ items: [T], by filter: Filter) -> [T] {
        switch filter {
        case .all:
            return items
        case .unfiled:
            return items.filter { $0.folderID == nil }
        case .folder(let id):
            let ids = folderAndDescendants(id)
            return items.filter { $0.folderID.map(ids.contains) ?? false }
        case .tag(let id):
            return items.filter { $0.tagIDs.contains(id) }
        case .bin:
            return []   // binned items live in binTodos / binNotes
        }
    }

    /// Splits items into sections by folder or label. Items keep their order within a section.
    func sections<T: Filable & Identifiable>(_ items: [T], by grouping: Grouping) -> [ItemSection<T>] {
        switch grouping {
        case .none:
            return items.isEmpty ? [] : [ItemSection(id: "all", title: "All", symbol: "tray.full", color: nil, items: items)]

        case .folder:
            var result: [ItemSection<T>] = []
            let inbox = items.filter { $0.folderID == nil }
            if !inbox.isEmpty {
                result.append(ItemSection(id: "folder:inbox", title: Self.inboxName, symbol: "tray", color: nil, items: inbox))
            }
            for (folder, _) in flattenedFolders() {
                let inFolder = items.filter { $0.folderID == folder.id }
                if !inFolder.isEmpty {
                    result.append(ItemSection(id: "folder:\(folder.id)", title: folderPath(folder.id),
                                              symbol: "folder", color: nil, items: inFolder))
                }
            }
            // Items whose folder was lost somehow still show up rather than disappearing.
            let known = Set(folders.map(\.id))
            let orphans = items.filter { $0.folderID.map { !known.contains($0) } ?? false }
            if !orphans.isEmpty {
                result.append(ItemSection(id: "folder:missing", title: "Other", symbol: "questionmark.folder", color: nil, items: orphans))
            }
            return result

        case .label:
            var result: [ItemSection<T>] = []
            for tag in sortedTags {
                let withTag = items.filter { $0.tagIDs.contains(tag.id) }
                if !withTag.isEmpty {
                    result.append(ItemSection(id: "tag:\(tag.id)", title: tag.name, symbol: "tag.fill",
                                              color: tag.color.color, items: withTag))
                }
            }
            let known = Set(tags.map(\.id))
            let unlabeled = items.filter { !$0.tagIDs.contains(where: known.contains) }
            if !unlabeled.isEmpty {
                result.append(ItemSection(id: "tag:none", title: "No Label", symbol: "tag.slash", color: nil, items: unlabeled))
            }
            return result
        }
    }

    /// Section headers are hidden when there's one section and it's just what the sidebar already says.
    func showsHeaders<T>(_ sections: [ItemSection<T>], grouping: Grouping, filter: Filter) -> Bool {
        guard grouping != .none else { return false }
        guard sections.count == 1 else { return sections.count > 1 }
        let obvious: String
        switch (grouping, filter) {
        case (.folder, .folder(let id)): obvious = "folder:\(id)"
        case (.folder, _): obvious = "folder:inbox"
        case (.label, .tag(let id)): obvious = "tag:\(id)"
        case (.label, _): obvious = "tag:none"
        default: obvious = ""
        }
        return sections[0].id != obvious
    }

    /// Where a new item goes when this filter is selected.
    func defaults(for filter: Filter) -> (folderID: UUID?, tagIDs: [UUID]) {
        switch filter {
        case .folder(let id): return (id, [])
        case .tag(let id): return (nil, [id])
        default: return (nil, [])
        }
    }

    func title(for filter: Filter) -> String {
        switch filter {
        case .all: return "All"
        case .unfiled: return Self.inboxName
        case .folder(let id): return folder(id)?.name ?? "Folder"
        case .tag(let id): return tag(id)?.name ?? "Label"
        case .bin: return "Bin"
        }
    }

    /// Sidebar badge: open to-dos plus notes matching the filter (respecting Show).
    func count(_ filter: Filter, showing kind: KindFilter) -> Int {
        let todoCount = kind == .notes ? 0 : filtered(todos.filter { !$0.done }, by: filter).count
        let noteCount = kind == .todos ? 0 : filtered(notes, by: filter).count
        return todoCount + noteCount
    }

    /// Open to-dos then notes, each in their manual order, matching the filter,
    /// the Show setting and a search.
    func entries(for filter: Filter, showing kind: KindFilter, search: String) -> [Entry] {
        let query = search.trimmingCharacters(in: .whitespaces)
        var result: [Entry] = []
        if kind != .notes {
            result += filtered(todos.filter { !$0.done }, by: filter)
                .filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }
                .map(Entry.todo)
        }
        if kind != .todos {
            result += filtered(notes, by: filter)
                .filter { query.isEmpty || $0.ownTitle.localizedCaseInsensitiveContains(query)
                    || $0.body.localizedCaseInsensitiveContains(query) }
                .map(Entry.note)   // the order they're dragged into (new notes go on top)
        }
        return result
    }

    func completedTodos(for filter: Filter, search: String) -> [TodoItem] {
        let query = search.trimmingCharacters(in: .whitespaces)
        return filtered(todos.filter(\.done), by: filter)
            .filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }
            .sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
    }

    /// Replaces a to-do with a note holding the same text, in the same folder with the same labels.
    @discardableResult
    func turnTodoIntoNote(_ id: UUID) -> UUID? {
        guard let todo = todos.first(where: { $0.id == id }) else { return nil }
        let note = Note(body: "", createdAt: todo.createdAt, updatedAt: Date(),
                        folderID: todo.folderID, tagIDs: todo.tagIDs, ownTitle: todo.title)
        notes.insert(note, at: 0)
        todos.removeAll { $0.id == id }
        return note.id
    }

    /// Replaces a note with a to-do. The note's title (or else its first line) becomes the to-do;
    /// any other text is kept in a note next to it, so nothing is lost.
    @discardableResult
    func turnNoteIntoTodo(_ id: UUID) -> Bool {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return false }
        let note = notes[index]
        let rest: String
        if note.hasOwnTitle {
            addTodo(note.title, folderID: note.folderID, tagIDs: note.tagIDs)
            rest = note.body.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            let lines = note.body.components(separatedBy: .newlines)
            rest = lines.dropFirst().joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            addTodo(note.firstLine ?? note.title, folderID: note.folderID, tagIDs: note.tagIDs)
        }
        if rest.isEmpty {
            notes.remove(at: index)
        } else {
            notes[index].body = rest
            notes[index].ownTitle = ""
            notes[index].updatedAt = Date()
        }
        return rest.isEmpty
    }

    // MARK: To-dos

    func addTodo(_ title: String, folderID: UUID?, tagIDs: [UUID]) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let item = TodoItem(title: trimmed, folderID: folderID, tagIDs: tagIDs)
        // After the last open to-do, so it lands at the bottom of its section.
        let index = todos.lastIndex(where: { !$0.done }).map { $0 + 1 } ?? 0
        todos.insert(item, at: index)
    }

    /// Inserts a to-do right after `anchor`, or at the end of its folder's open to-dos.
    @discardableResult
    func insertTodo(after anchor: UUID?, folderID: UUID?, tagIDs: [UUID], title: String = "") -> UUID {
        let item = TodoItem(title: title, folderID: folderID, tagIDs: tagIDs)
        let index: Int
        if let anchor, let i = todos.firstIndex(where: { $0.id == anchor }) {
            index = i + 1
        } else if let i = todos.lastIndex(where: { !$0.done && $0.folderID == folderID }) {
            index = i + 1
        } else {
            index = todos.lastIndex(where: { !$0.done }).map { $0 + 1 } ?? 0
        }
        todos.insert(item, at: index)
        return item.id
    }

    /// Drops a to-do whose text was left empty (e.g. a new one that was never typed in).
    func removeTodoIfEmpty(_ id: UUID) {
        guard let i = todos.firstIndex(where: { $0.id == id }),
              todos[i].title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        todos.remove(at: i)
    }

    /// Folder and labels for a to-do added inside a list section.
    func newTodoTarget(sectionID: String, filter: Filter) -> (folderID: UUID?, tagIDs: [UUID]) {
        var target = defaults(for: filter)
        if sectionID == "folder:inbox" {
            target.folderID = nil
        } else if sectionID.hasPrefix("folder:"), let id = UUID(uuidString: String(sectionID.dropFirst(7))) {
            target.folderID = id
        } else if sectionID.hasPrefix("tag:"), let id = UUID(uuidString: String(sectionID.dropFirst(4))),
                  !target.tagIDs.contains(id) {
            target.tagIDs.append(id)
        }
        return target
    }

    /// Open to-dos and notes directly inside a folder (nil = Inbox), for the sidebar.
    func files(inFolder folderID: UUID?, showing kind: KindFilter) -> [Entry] {
        var result: [Entry] = []
        if kind != .notes {
            result += todos.filter { !$0.done && $0.folderID == folderID }.map(Entry.todo)
        }
        if kind != .todos {
            // Notes keep the order they're dragged into in the sidebar (new notes go on top).
            result += notes.filter { $0.folderID == folderID }.map(Entry.note)
        }
        return result
    }

    /// Moves a note into a folder (nil = Inbox), at the top of it (dropping it on a folder in the sidebar).
    func moveNote(_ id: UUID, intoFolder folderID: UUID?) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        var note = notes.remove(at: i)
        note.folderID = folderID
        notes.insert(note, at: 0)
    }

    /// Moves a note into another note's place while it's dragged over it. The sidebar keeps this
    /// within one folder; the middle list allows any two notes it shows side by side.
    func moveNote(_ id: UUID, to target: UUID, sameFolderOnly: Bool = true) {
        guard let from = notes.firstIndex(where: { $0.id == id }),
              let to = notes.firstIndex(where: { $0.id == target }),
              !sameFolderOnly || notes[from].folderID == notes[to].folderID else { return }
        notes.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
    }

    func toggle(_ id: UUID) {
        guard let i = todos.firstIndex(where: { $0.id == id }) else { return }
        todos[i].done.toggle()
        todos[i].completedAt = todos[i].done ? Date() : nil
    }

    // MARK: Board

    /// Puts a to-do in a board column. Complete ticks it off; any other column unticks it.
    func setStage(_ id: UUID, _ stage: TodoStage) {
        guard let i = todos.firstIndex(where: { $0.id == id }), todos[i].stage != stage else { return }
        if stage == .complete {
            todos[i].done = true
            todos[i].completedAt = Date()
        } else {
            todos[i].done = false
            todos[i].completedAt = nil
            todos[i].status = stage
        }
    }

    /// Moves a to-do to a column: into `target`'s place if given, otherwise to the end of the column.
    func moveTodo(_ id: UUID, to stage: TodoStage, before target: UUID? = nil) {
        setStage(id, stage)
        guard let from = todos.firstIndex(where: { $0.id == id }) else { return }
        if let target, target != id, let to = todos.firstIndex(where: { $0.id == target }) {
            todos.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
        } else if target == nil, let last = todos.lastIndex(where: { $0.id != id && $0.stage == stage }), last > from {
            todos.move(fromOffsets: IndexSet(integer: from), toOffset: last + 1)
        }
    }


    // MARK: Bin

    var binCount: Int { binTodos.count + binNotes.count }

    func binTodo(_ id: UUID) {
        guard let index = todos.firstIndex(where: { $0.id == id }) else { return }
        binTodos.insert(Binned(item: todos[index], deletedAt: Date()), at: 0)
        todos.remove(at: index)
    }

    func binNote(_ id: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        binNotes.insert(Binned(item: notes[index], deletedAt: Date()), at: 0)
        notes.remove(at: index)
    }

    func bin(_ ref: ItemRef) {
        switch ref {
        case .todo(let id): binTodo(id)
        case .note(let id): binNote(id)
        }
    }

    func completedIDs(in filter: Filter) -> [UUID] {
        filtered(todos.filter(\.done), by: filter).map(\.id)
    }

    func binCompleted(in filter: Filter) {
        for id in completedIDs(in: filter) { binTodo(id) }
    }

    /// Puts an item back. If its folder or labels were deleted meanwhile, it goes to the Inbox / loses them.
    func restore(_ ref: ItemRef) {
        let folderIDs = Set(folders.map(\.id))
        let tagIDs = Set(tags.map(\.id))
        switch ref {
        case .todo(let id):
            guard let index = binTodos.firstIndex(where: { $0.id == id }) else { return }
            var todo = binTodos.remove(at: index).item
            if let folder = todo.folderID, !folderIDs.contains(folder) { todo.folderID = nil }
            todo.tagIDs.removeAll { !tagIDs.contains($0) }
            if todo.done {
                todos.append(todo)
            } else {
                let at = todos.lastIndex(where: { !$0.done }).map { $0 + 1 } ?? 0
                todos.insert(todo, at: at)
            }
        case .note(let id):
            guard let index = binNotes.firstIndex(where: { $0.id == id }) else { return }
            var note = binNotes.remove(at: index).item
            if let folder = note.folderID, !folderIDs.contains(folder) { note.folderID = nil }
            note.tagIDs.removeAll { !tagIDs.contains($0) }
            notes.insert(note, at: 0)
        }
    }

    func deleteForever(_ ref: ItemRef) {
        switch ref {
        case .todo(let id): binTodos.removeAll { $0.id == id }
        case .note(let id): binNotes.removeAll { $0.id == id }
        }
    }

    func emptyBin() {
        binTodos.removeAll()
        binNotes.removeAll()
    }

    /// A short name for an item, for confirmation messages.
    func displayName(_ ref: ItemRef) -> String {
        switch ref {
        case .todo(let id):
            return (todos.first { $0.id == id } ?? binTodos.first { $0.id == id }?.item)?.title ?? "this to-do"
        case .note(let id):
            return (notes.first { $0.id == id } ?? binNotes.first { $0.id == id }?.item)?.title ?? "this note"
        }
    }

    /// Reorders one section's to-dos. `groupIDs` is the section in its current order;
    /// the moved items swap into the positions that section already holds in the full list.
    func moveTodos(in groupIDs: [UUID], from source: IndexSet, to destination: Int) {
        var reordered = groupIDs
        reordered.move(fromOffsets: source, toOffset: destination)
        let members = Set(groupIDs)
        let slots = todos.indices.filter { members.contains(todos[$0].id) }
        guard slots.count == reordered.count else { return }
        let byID = Dictionary(uniqueKeysWithValues: todos.map { ($0.id, $0) })
        var updated = todos
        for (slot, id) in zip(slots, reordered) {
            if let item = byID[id] { updated[slot] = item }
        }
        todos = updated
    }

    func titleBinding(_ id: UUID) -> Binding<String> {
        Binding(
            get: { self.todos.first(where: { $0.id == id })?.title ?? "" },
            set: { newValue in
                guard let i = self.todos.firstIndex(where: { $0.id == id }) else { return }
                self.todos[i].title = newValue
            }
        )
    }

    // MARK: Notes

    @discardableResult
    func newNote(folderID: UUID?, tagIDs: [UUID]) -> UUID {
        let note = Note(folderID: folderID, tagIDs: tagIDs)
        notes.insert(note, at: 0)
        return note.id
    }


    func noteTitleBinding(_ id: UUID) -> Binding<String> {
        Binding(
            get: { self.notes.first(where: { $0.id == id })?.ownTitle ?? "" },
            set: { newValue in
                guard let i = self.notes.firstIndex(where: { $0.id == id }),
                      self.notes[i].ownTitle != newValue else { return }
                self.notes[i].ownTitle = newValue
                self.notes[i].updatedAt = Date()
            }
        )
    }

    func bodyBinding(_ id: UUID) -> Binding<String> {
        Binding(
            get: { self.notes.first(where: { $0.id == id })?.body ?? "" },
            set: { newValue in
                guard let i = self.notes.firstIndex(where: { $0.id == id }),
                      self.notes[i].body != newValue else { return }
                self.notes[i].body = newValue
                self.notes[i].updatedAt = Date()
            }
        )
    }
}

// MARK: - App state

/// The "Show" setting: everything, or only one kind of item.
enum KindFilter: String, CaseIterable {
    case all, todos, notes

    var title: String {
        switch self {
        case .all: return "To-Dos and Notes"
        case .todos: return "Only To-Dos"
        case .notes: return "Only Notes"
        }
    }
}

/// One row in a folder's list: a to-do or a note.
enum Entry: Identifiable, Filable {
    case todo(TodoItem)
    case note(Note)

    var id: String {
        switch self {
        case .todo(let t): return "todo:\(t.id)"
        case .note(let n): return "note:\(n.id)"
        }
    }
    var folderID: UUID? {
        switch self {
        case .todo(let t): return t.folderID
        case .note(let n): return n.folderID
        }
    }
    var tagIDs: [UUID] {
        switch self {
        case .todo(let t): return t.tagIDs
        case .note(let n): return n.tagIDs
        }
    }
    var todo: TodoItem? { if case .todo(let t) = self { return t } else { return nil } }
    var note: Note? { if case .note(let n) = self { return n } else { return nil } }
}

/// Asks for the name sheet (new or rename folder, new or edit label).
enum EditRequest: Identifiable {
    case newFolder(parentID: UUID?, moving: ItemRef?)
    case renameFolder(UUID)
    case newTag(applyTo: ItemRef?)
    case editTag(UUID)

    var id: String {
        switch self {
        case .newFolder(let parent, _): return "newFolder:\(parent?.uuidString ?? "")"
        case .renameFolder(let id): return "renameFolder:\(id)"
        case .newTag: return "newTag"
        case .editTag(let id): return "editTag:\(id)"
        }
    }
}

/// A delete waiting for confirmation.
enum DeleteRequest: Identifiable {
    case toBin(ItemRef)
    case completedToBin(Filter, count: Int)
    case forever(ItemRef)
    case emptyBin(count: Int)

    var id: String {
        switch self {
        case .toBin(let ref): return "bin:\(ref)"
        case .completedToBin(let filter, _): return "completed:\(filter.storageKey)"
        case .forever(let ref): return "forever:\(ref)"
        case .emptyBin: return "emptyBin"
        }
    }
}

/// UI and window settings, remembered between launches.
final class AppState: ObservableObject {
    private let defaults = UserDefaults.standard

    @Published var alwaysOnTop: Bool { didSet { defaults.set(alwaysOnTop, forKey: "alwaysOnTop") } }
    @Published var showDockIcon: Bool { didSet { defaults.set(showDockIcon, forKey: "showDockIcon") } }
    @Published var showSidebar: Bool { didSet { defaults.set(showSidebar, forKey: "showSidebar") } }
    /// Width of the expanded sidebar, set by dragging its edge.
    @Published var sidebarWidth: CGFloat { didSet { defaults.set(Double(sidebarWidth), forKey: "sidebarWidth") } }
    /// Folders the person has folded shut in the sidebar. Everything else is open,
    /// so new folders start open.
    @Published var collapsedFolders: Set<UUID> {
        didSet { defaults.set(collapsedFolders.map(\.uuidString), forKey: "collapsedFolders") }
    }

    static let sidebarWidthRange: ClosedRange<CGFloat> = 140...360

    /// Width of the list column when a note is open beside it, set by dragging its edge.
    @Published var listWidth: CGFloat { didSet { defaults.set(Double(listWidth), forKey: "listWidth") } }
    static let defaultListWidth: CGFloat = 300
    static let minListWidth: CGFloat = 220
    /// The note beside the list always keeps at least this much room.
    static let minNoteWidth: CGFloat = 260
    /// Stands in for the Inbox in `collapsedFolders`.
    static let inboxKey = UUID(uuidString: "00000000-0000-0000-0000-00000000B0C5")!
    static let defaultSidebarWidth: CGFloat = 190

    func isExpanded(_ folderID: UUID) -> Binding<Bool> {
        Binding(
            get: { !self.collapsedFolders.contains(folderID) },
            set: { open in
                if open { self.collapsedFolders.remove(folderID) } else { self.collapsedFolders.insert(folderID) }
            }
        )
    }
    @Published var filter: Filter { didSet { defaults.set(filter.storageKey, forKey: "filter") } }
    @Published var grouping: Grouping { didSet { defaults.set(grouping.rawValue, forKey: "grouping") } }
    @Published var kindFilter: KindFilter { didSet { defaults.set(kindFilter.rawValue, forKey: "kindFilter") } }

    @Published var editRequest: EditRequest?
    /// Waiting for the person to confirm a delete.
    @Published var pendingDelete: DeleteRequest?
    /// The open note fills the window, with the sidebar and list hidden.
    @Published var focusMode = false
    /// Mini mode: the window is put away and Doris is a small icon in the screen's top-right corner.
    @Published var miniMode = false
    /// A to-do whose text field should take the cursor (just added in the list).
    @Published var editingTodoID: UUID?
    /// A to-do to scroll to and briefly highlight (clicked in the sidebar).
    @Published var revealTodoID: UUID?
    /// The note open in the editor.
    @Published var openNoteID: UUID? { didSet { if openNoteID == nil { focusMode = false } } }
    /// Set when a note was just created, so its editor takes the cursor.
    @Published var focusNoteID: UUID?
    /// Bumped to move the cursor from a note's title into its text (Return in the title).
    @Published var focusNoteBody = 0
    /// The note being dragged in the sidebar, if any.
    var draggingNoteID: UUID?
    /// The card being dragged on the board, if any.
    var draggingTodoID: UUID?
    /// The folder being dragged in the sidebar, if any.
    var draggingFolderID: UUID?

    /// Folders and labels shown as a board instead of a list (by their storage key).
    @Published var boardFilters: Set<String> {
        didSet { defaults.set(Array(boardFilters), forKey: "boardFilters") }
    }

    /// Folders and labels switched back to a list while new views open as boards (Settings → General).
    @Published var listFilters: Set<String> {
        didSet { defaults.set(Array(listFilters), forKey: "listFilters") }
    }

    /// Settings → General: whether folders and labels open as a board unless switched to a list.
    var boardsByDefault: Bool { defaults.string(forKey: AppSettings.defaultLayoutKey) == "board" }

    func isBoard(_ filter: Filter) -> Bool {
        guard filter != .bin else { return false }
        let key = filter.storageKey
        return boardFilters.contains(key) || (boardsByDefault && !listFilters.contains(key))
    }

    func setBoard(_ on: Bool, for filter: Filter) {
        let key = filter.storageKey
        if on {
            boardFilters.insert(key)
            listFilters.remove(key)
        } else {
            boardFilters.remove(key)
            if boardsByDefault { listFilters.insert(key) }
        }
    }
    @Published var search = ""

    /// Bumped to ask the list to focus the "add a to-do" field.
    @Published var focusNewTodo = 0

    /// Settings the app kept under its old name, Todo Yeah.
    private static let carriedOverKeys = [
        "alwaysOnTop", "showDockIcon", "showSidebar", "tab", "filter", "todoGrouping", "noteGrouping",
        "showCompleted", "showNotesList", "NSWindow Frame DorisMainWindow",
    ]

    private static func copySettingsFromTodoYeah(into defaults: UserDefaults) {
        guard !defaults.bool(forKey: "copiedSettingsFromTodoYeah") else { return }
        defaults.set(true, forKey: "copiedSettingsFromTodoYeah")
        guard let old = UserDefaults(suiteName: "local.todoyeah.app") else { return }
        for key in carriedOverKeys {
            let oldKey = key.replacingOccurrences(of: "DorisMainWindow", with: "TodoYeahMainWindow")
            if defaults.object(forKey: key) == nil, let value = old.object(forKey: oldKey) {
                defaults.set(value, forKey: key)
            }
        }
    }

    init() {
        Self.copySettingsFromTodoYeah(into: .standard)
        defaults.register(defaults: [
            "alwaysOnTop": true, "showDockIcon": true, "showSidebar": true,
            "sidebarWidth": Double(Self.defaultSidebarWidth),
            "listWidth": Double(Self.defaultListWidth),
            "filter": "all", "kindFilter": KindFilter.all.rawValue,
            // Before the tabs were merged, the to-do list's grouping was its own setting.
            "grouping": defaults.string(forKey: "todoGrouping") ?? Grouping.folder.rawValue,
        ])
        alwaysOnTop = defaults.bool(forKey: "alwaysOnTop")
        showDockIcon = defaults.bool(forKey: "showDockIcon")
        showSidebar = defaults.bool(forKey: "showSidebar")
        let width = CGFloat(defaults.double(forKey: "sidebarWidth"))
        sidebarWidth = min(max(width, Self.sidebarWidthRange.lowerBound), Self.sidebarWidthRange.upperBound)
        listWidth = max(CGFloat(defaults.double(forKey: "listWidth")), Self.minListWidth)
        collapsedFolders = Set((defaults.stringArray(forKey: "collapsedFolders") ?? []).compactMap(UUID.init(uuidString:)))
        boardFilters = Set(defaults.stringArray(forKey: "boardFilters") ?? [])
        listFilters = Set(defaults.stringArray(forKey: "listFilters") ?? [])
        filter = Filter(storageKey: defaults.string(forKey: "filter") ?? "all")
        grouping = Grouping(rawValue: defaults.string(forKey: "grouping") ?? "") ?? .folder
        kindFilter = KindFilter(rawValue: defaults.string(forKey: "kindFilter") ?? "") ?? .all
        // Settings → General's default layout lives in UserDefaults; redraw when it changes.
        lastBoardsByDefault = boardsByDefault
        layoutObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification,
                                                                object: nil, queue: .main) { [weak self] _ in
            guard let self, self.boardsByDefault != self.lastBoardsByDefault else { return }
            self.lastBoardsByDefault = self.boardsByDefault
            self.objectWillChange.send()
        }
    }

    private var lastBoardsByDefault = false
    private var layoutObserver: NSObjectProtocol?
}
