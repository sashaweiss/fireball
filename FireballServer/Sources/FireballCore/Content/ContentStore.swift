import Foundation

/// An entry that was read, but can't be used.
struct RejectedEntry: Sendable {
    let entry: Entry
    let pack: Pack
    /// What's used instead, if this is an edit.
    let original: Entry?
    /// Empty if the problem is elsewhere in its pack.
    let issues: [ContentIssue]
}

/// Loads and saves rules content: the bundled SRD, other books in `books/`,
/// homebrew in `packs/`, and changes to the SRD and books in `edits/`.
actor ContentStore {
    static let srd: Pack = {
        do {
            return try Pack.read(data: Data(EmbeddedText.srd.utf8))
        } catch {
            fatalError("the bundled SRD is invalid: \(error)")
        }
    }()

    /// Tells whether a file has changed.
    private struct FileState: Equatable {
        let modified: Date?
        let size: Int?
    }

    private struct Snapshot {
        let files: [URL: FileState]
        let books: [(file: URL, pack: Pack)]
        /// What could be read, even if it isn't used.
        let packs: [(file: URL, pack: Pack)]
        let edits: [(file: URL, edit: ContentEdit)]
        let settings: Settings
        /// From reading the files.
        let problems: [ContentProblem]
        let content: Content

        func pack(entry: EntryID) -> (file: URL, pack: Pack)? {
            packs.first { $0.pack.entries.contains { $0.id == entry } }
        }

        /// A book's entry, without any edit.
        func original(id: EntryID) -> Entry? {
            ([ContentStore.srd] + books.map { $0.pack }).lazy.flatMap { $0.entries }
                .first { $0.id == id }
        }

        /// Edits to a book that's off are kept as they are until it's on again.
        func checkIsOn(bookEntry id: EntryID) throws {
            guard
                content.turnedOff[id] != nil,
                let book = books.first(where: { $0.pack.entries.contains { $0.id == id } })
            else { return }
            throw ContentError("\(book.pack.name) is turned off; turn it on first")
        }

        /// Including those in packs that can't be used.
        var allEntries: [EntryID: Entry] {
            let read = packs.flatMap { $0.pack.entries }.map { ($0.id, $0) }
            return content.entries.merging(read) { used, _ in used }
        }
    }

    private let directory: URL
    private var snapshot: Snapshot?

    init(directory: URL) {
        self.directory = directory
    }

    private var booksDirectory: URL { directory.appendingPathComponent("books") }
    private var packsDirectory: URL { directory.appendingPathComponent("packs") }
    private var editsDirectory: URL { directory.appendingPathComponent("edits") }
    private var settingsFile: URL { directory.appendingPathComponent("settings.json") }

    /// The current content. Reads the files again if any have changed.
    func content() -> Content { load().content }

    func rejected() -> [RejectedEntry] {
        let loaded = load()
        guard !loaded.content.problems.isEmpty else { return [] }
        let all = loaded.allEntries
        let issues = { (entry: Entry) in
            ContentValidator.issues(
                entry: entry,
                otherEntries: all,
                turnedOff: loaded.content.turnedOff,
            )
        }
        let edits = loaded.edits.map { $0.edit }.compactMap { edit -> RejectedEntry? in
            guard
                loaded.content.edits[edit.id] == nil,
                edit.entry.id == edit.id,
                let original = loaded.content.original(id: edit.id)
            else { return nil }
            return RejectedEntry(
                entry: edit.entry,
                pack: loaded.content.packs.first { $0.entries.contains(original) } ?? Self.srd,
                original: original,
                issues: issues(edit.entry),
            )
        }
        let homebrew = loaded.packs.flatMap { _, pack in
            pack.entries.filter {
                loaded.content.entries[$0.id] == nil && loaded.content.turnedOff[$0.id] == nil
            }.map {
                RejectedEntry(entry: $0, pack: pack, original: nil, issues: issues($0))
            }
        }
        return edits + homebrew
    }

    private func load() -> Snapshot {
        let bookFiles = files(directory: booksDirectory)
        let packFiles = files(directory: packsDirectory)
        let editFiles = files(directory: editsDirectory)
        let settingsFiles = files(directory: directory).filter { $0.key == settingsFile }
        let files = packFiles.merging(editFiles) { first, _ in first }
            .merging(bookFiles) { first, _ in first }
            .merging(settingsFiles) { first, _ in first }
        if let snapshot, snapshot.files == files { return snapshot }

        var problems: [ContentProblem] = []
        var isComplete = true
        func read<T: VersionedFile>(_ type: T.Type, files: [URL: FileState]) -> [(URL, T)] {
            files.keys.sorted { $0.path < $1.path }.compactMap { file in
                do {
                    return (file, try StrictJSON.read(type, data: Data(contentsOf: file)))
                } catch {
                    let issues = (error as? ContentError)?.issues
                    // It might be readable next time, without having changed.
                    if issues == nil { isComplete = false }
                    problems.append(ContentProblem(
                        source: file.lastPathComponent,
                        issues: issues ?? [ContentIssue(path: "", message: "\(error)")],
                    ))
                    return nil
                }
            }
        }
        // The SRD might be next to them, but it's bundled.
        let books = read(Pack.self, files: bookFiles).filter { $0.1.id != Self.srd.id }
        let packs = read(Pack.self, files: packFiles)
        let edits = read(ContentEdit.self, files: editFiles)
        let settings = read(Settings.self, files: settingsFiles).first?.1 ?? Settings()
        let content = Content(
            srd: Self.srd,
            books: books.map { $0.1 },
            homebrew: packs.map { $0.1 },
            edits: edits.map { $0.1 },
            disabledPacks: settings.disabledPacks,
            problems: problems,
        )
        for problem in content.problems {
            for issue in problem.issues { Logger.warn("\(problem.source): \(issue)") }
        }
        let loaded = Snapshot(
            files: files,
            books: books,
            packs: packs,
            edits: edits,
            settings: settings,
            problems: problems,
            content: content,
        )
        snapshot = isComplete ? loaded : nil
        return loaded
    }

    private func files(directory: URL) -> [URL: FileState] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        // Built from `directory` so that the same file always has an equal URL.
        let files = names.map { directory.appendingPathComponent($0) }
        let states = files.filter { $0.pathExtension == "json" }.map { file in
            let attributes = try? FileManager.default
                .attributesOfItem(atPath: file.resolvingSymlinksInPath().path)
            return (file, FileState(
                modified: attributes?[.modificationDate] as? Date,
                size: attributes?[.size] as? Int,
            ))
        }
        return Dictionary(uniqueKeysWithValues: states)
    }

    // MARK: - Entries

    /// Adds entries, or changes those that exist: in place if they're homebrew,
    /// and as edits if they're from a book. Saves all of them or none.
    /// `packID` is the homebrew pack to put them in; nil keeps them where they
    /// are.
    func save(_ entries: [Entry], packID: String? = nil) throws {
        let loaded = load()
        var packs = loaded.packs
        var edits = loaded.edits
        var changed: Set<URL> = []
        for entry in entries {
            let home = packs.firstIndex { $0.pack.entries.contains { $0.id == entry.id } }
            let homebrew = home.flatMap { packs[$0].pack.entries.first { $0.id == entry.id } }
            let original = homebrew == nil ? loaded.original(id: entry.id) : nil
            if let current = homebrew ?? original {
                guard current.details.kind == entry.details.kind else {
                    throw ContentError("an entry's kind can't change")
                }
            } else if UUID(uuidString: entry.id.string) == nil {
                throw ContentError("a new entry's ID must be a UUID")
            }
            if let original {
                try loaded.checkIsOn(bookEntry: entry.id)
                let file = edits.first { $0.edit.id == entry.id }?.file ?? editFile(id: entry.id)
                edits.removeAll { $0.edit.id == entry.id }
                changed.insert(file)
                if original != entry { edits.append((file, ContentEdit(original: original, entry: entry))) }
                continue
            }
            let target: Int
            if let packID {
                guard let index = packs.firstIndex(where: { $0.pack.id == packID }) else {
                    throw Self.noSuchPack
                }
                target = index
            } else if let home {
                target = home
            } else if let index = packs.firstIndex(where: { isDefaultPack($0.file) }) {
                target = index
            } else {
                let file = loaded.files.keys.first { isDefaultPack($0) }
                    ?? packsDirectory.appendingPathComponent("homebrew.json")
                packs.append((file, Pack(id: UUID().uuidString, name: "Homebrew")))
                target = packs.count - 1
            }
            let targetPack = packs[target].pack
            guard home == target || !loaded.settings.disabledPacks.contains(targetPack.id) else {
                throw ContentError("\(targetPack.name) is turned off; turn it on first")
            }
            if let home {
                changed.insert(packs[home].file)
                if home == target {
                    packs[home].pack.entries = packs[home].pack.entries
                        .map { $0.id == entry.id ? entry : $0 }
                    continue
                }
                packs[home].pack.entries.removeAll { $0.id == entry.id }
            }
            packs[target].pack.entries.append(entry)
            changed.insert(packs[target].file)
        }
        try check(
            entries: entries,
            packs: packs.map { $0.pack },
            edits: edits.map { $0.edit },
            loaded: loaded,
        )
        for (file, pack) in packs where changed.contains(file) {
            try write(pack, file: file, loaded: loaded)
        }
        for (file, edit) in edits where changed.contains(file) {
            try write(edit, file: file, loaded: loaded)
        }
        for (file, edit) in loaded.edits where !edits.contains(where: { $0.edit.id == edit.id }) {
            try FileManager.default.removeItem(at: file)
        }
        snapshot = nil
    }

    // Some disks ignore case.
    private func isDefaultPack(_ file: URL) -> Bool {
        file.deletingLastPathComponent().lastPathComponent == "packs"
            && file.lastPathComponent.lowercased() == "homebrew.json"
    }

    private func editFile(id: EntryID) -> URL {
        let name = id.string.replacingOccurrences(of: ":", with: "_")
            .replacingOccurrences(of: "/", with: "__")
        return editsDirectory.appendingPathComponent("\(name).json")
    }

    /// Goes back to a book entry's original.
    func revert(id: EntryID) throws {
        let loaded = load()
        try loaded.checkIsOn(bookEntry: id)
        let files = loaded.edits.filter { $0.edit.id == id }.map { $0.file }
        let edits = loaded.edits.map { $0.edit }.filter { $0.id != id }
        try check(packs: loaded.packs.map { $0.pack }, edits: edits, loaded: loaded)
        for file in files { try FileManager.default.removeItem(at: file) }
        snapshot = nil
    }

    /// Deletes a homebrew entry that no other entry uses.
    func delete(id: EntryID) throws {
        let loaded = load()
        guard let (file, existing) = loaded.pack(entry: id) else {
            throw ContentError("no such entry")
        }
        var pack = existing
        let edited = Dictionary(
            loaded.edits.map { ($0.edit.id, $0.edit.entry) },
            uniquingKeysWith: { _, last in last },
        )
        let others = loaded.content.entries.values
            + loaded.content.turnedOff.values.map { edited[$0.id] ?? $0 }
        let users = try others.filter { entry in
            guard entry.id != id else { return false }
            return try String(decoding: StrictJSON.write(entry), as: UTF8.self)
                .contains(id.string)
        }
        guard users.isEmpty else {
            let names = users.map { $0.name }.sorted().formatted(.list(type: .and))
            throw ContentError("\(names) still \(users.count == 1 ? "uses" : "use") this")
        }
        pack.entries.removeAll { $0.id == id }
        let packs = loaded.packs.filter { $0.file != file }.map { $0.pack } + [pack]
        try check(packs: packs, edits: loaded.edits.map { $0.edit }, loaded: loaded)
        try write(pack, file: file, loaded: loaded)
    }

    // MARK: - Packs

    private static let noSuchPack = ContentError("no such pack")

    func packs() -> PackList {
        let loaded = load()
        func summary(pack: Pack, kind: PackSummary.Kind, file: URL?) -> PackSummary {
            let ids = Set(pack.entries.map { $0.id })
            return PackSummary(
                id: pack.id,
                name: pack.name,
                author: pack.author,
                kind: kind,
                file: file?.path,
                entryCount: pack.entries.count,
                editCount: loaded.edits.count { ids.contains($0.edit.id) },
                isEnabled: kind == .srd || !loaded.settings.disabledPacks.contains(pack.id),
                isInUse: loaded.content.packs.contains { $0.id == pack.id },
            )
        }
        return PackList(
            directory: directory.path,
            packs: [summary(pack: Self.srd, kind: .srd, file: nil)]
                + loaded.books.map { summary(pack: $0.pack, kind: .book, file: $0.file) }
                + loaded.packs.map { summary(pack: $0.pack, kind: .homebrew, file: $0.file) },
            problems: loaded.content.problems,
        )
    }

    /// Turns books and homebrew on or off. What uses one that's off keeps
    /// working, but without its entries.
    func setPacks(ids: [String], isEnabled: Bool) throws {
        let loaded = load()
        let known = Set((loaded.books + loaded.packs).map { $0.pack.id })
        guard known.isSuperset(of: ids) else { throw Self.noSuchPack }
        var settings = loaded.settings
        settings.disabledPacks.removeAll { ids.contains($0) }
        if !isEnabled { settings.disabledPacks += ids }
        try write(settings, file: settingsFile, loaded: loaded)
    }

    /// Makes an empty homebrew pack.
    func addPack(name: String) throws -> String {
        let loaded = load()
        let pack = Pack(id: UUID().uuidString, name: try Self.packName(name))
        let file = unusedFile(name: pack.name, directory: packsDirectory)
        try write(pack, file: file, loaded: loaded)
        return pack.id
    }

    func updatePack(id: String, name: String, author: String?) throws {
        let loaded = load()
        guard let (file, existing) = loaded.packs.first(where: { $0.pack.id == id }) else {
            throw Self.noSuchPack
        }
        var pack = existing
        pack.name = try Self.packName(name)
        pack.author = author.flatMap { $0.isEmpty ? nil : $0 }
        try write(pack, file: file, loaded: loaded)
    }

    /// The pack's file, for sharing. Doesn't include edits.
    func exportPack(id: String) throws -> (name: String, data: Data) {
        let loaded = load()
        guard
            let pack = ([Self.srd] + (loaded.books + loaded.packs).map { $0.pack })
                .first(where: { $0.id == id })
        else { throw Self.noSuchPack }
        return ("\(Self.fileName(pack.name)).json", try StrictJSON.write(pack))
    }

    /// Adds a pack from a file. With `isReplacing`, it can take the place of one
    /// with the same ID.
    func importPack(data: Data, isReplacing: Bool) throws -> PackImport {
        let pack = try StrictJSON.read(Pack.self, data: data)
        guard pack.id != Self.srd.id else { throw ContentError("the SRD is already included") }
        let loaded = load()
        let existing = (loaded.books + loaded.packs).first { $0.pack.id == pack.id }
        if let existing, !isReplacing {
            return PackImport(name: pack.name, isAdded: false, existing: existing.pack.name)
        }
        // Homebrew can be changed in place. Other packs' entries get edits.
        let isBook = UUID(uuidString: pack.id) == nil
        let problems = newProblems(
            books: loaded.books.map { $0.pack }.filter { $0.id != pack.id } + (isBook ? [pack] : []),
            packs: loaded.packs.map { $0.pack }.filter { $0.id != pack.id } + (isBook ? [] : [pack]),
            edits: loaded.edits.map { $0.edit },
            // Checked even if it's off, so that it can be turned on.
            disabledPacks: loaded.settings.disabledPacks.filter { $0 != pack.id },
            loaded: loaded,
        )
        guard problems.isEmpty else {
            let more = problems.count > 5 ? ["and \(problems.count - 5) more"] : []
            let list = (problems.prefix(5).map { "\($0)" } + more).joined(separator: "; ")
            throw ContentError("This pack can't be used: \(list)")
        }
        let folder = isBook ? booksDirectory : packsDirectory
        let file = existing?.file ?? unusedFile(name: isBook ? pack.id : pack.name, directory: folder)
        if let existing { try keepRemoved(file: existing.file) }
        try write(pack, file: file, loaded: loaded)
        return PackImport(name: pack.name, isAdded: true, existing: existing?.pack.name)
    }

    /// Stops using a pack. Its file goes in `removed/`, in case it's the only
    /// copy.
    func removePack(id: String) throws {
        let loaded = load()
        guard let (file, _) = (loaded.books + loaded.packs).first(where: { $0.pack.id == id }) else {
            throw Self.noSuchPack
        }
        try check(
            books: loaded.books.map { $0.pack }.filter { $0.id != id },
            packs: loaded.packs.map { $0.pack }.filter { $0.id != id },
            edits: loaded.edits.map { $0.edit },
            loaded: loaded,
        )
        if loaded.settings.disabledPacks.contains(id) {
            // Or it would be off if it's imported again.
            try setPacks(ids: [id], isEnabled: true)
        }
        try keepRemoved(file: file)
        try FileManager.default.removeItem(at: file)
        snapshot = nil
    }

    private func keepRemoved(file: URL) throws {
        let folder = directory.appendingPathComponent("removed")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = file.deletingPathExtension().lastPathComponent
        try Data(contentsOf: file).write(to: unusedFile(name: name, directory: folder))
    }

    private static func packName(_ name: String) throws -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw ContentError("a pack needs a name") }
        return name
    }

    /// Only what works in any system's file names.
    private static func fileName(_ name: String) -> String {
        let words = name.lowercased().split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        return words.isEmpty ? "pack" : words.joined(separator: "-")
    }

    private func unusedFile(name: String, directory: URL) -> URL {
        let name = Self.fileName(name)
        let names = [name] + (2...10000).map { "\(name)-\($0)" }
        let files = names.lazy.map { directory.appendingPathComponent("\($0).json") }
        return files.first { !FileManager.default.fileExists(atPath: $0.path) }
            ?? directory.appendingPathComponent("\(UUID().uuidString).json")
    }

    // MARK: - Checks

    /// Rejects changes to entries that have issues, or that would break
    /// anything that works now.
    private func check(
        entries: [Entry] = [],
        books: [Pack]? = nil,
        packs: [Pack],
        edits: [ContentEdit],
        loaded: Snapshot,
    ) throws {
        // Its pack might need several entries fixed, one at a time.
        let isRepair = entries.contains {
            loaded.content.entries[$0.id] == nil && loaded.allEntries[$0.id] != nil
        }
        let saved = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        let all = (isRepair ? loaded.allEntries : loaded.content.entries)
            .merging(saved) { _, saved in saved }
        let issues = entries.enumerated().flatMap { index, entry in
            ContentValidator.issues(
                entry: entry,
                otherEntries: all,
                turnedOff: loaded.content.turnedOff,
            ).map {
                // The form shows the first one.
                index == 0 ? $0 : ContentIssue(path: "", message: "\(entry.name): \($0)")
            }
        }
        guard issues.isEmpty else { throw ContentError(issues: issues) }
        let broken = newProblems(books: books, packs: packs, edits: edits, loaded: loaded)
        guard broken.isEmpty else {
            throw ContentError(issues: broken.map {
                ContentIssue(path: "", message: "this would break \($0)")
            })
        }
        // The rest of its pack might have problems.
        let content = content(books: books, packs: packs, edits: edits, loaded: loaded)
        guard isRepair || entries.allSatisfy({ content.entries[$0.id] == $0 }) else {
            throw ContentError("the pack this belongs to has problems; fix those first")
        }
    }

    private func content(
        books: [Pack]?,
        packs: [Pack],
        edits: [ContentEdit],
        disabledPacks: [String]? = nil,
        loaded: Snapshot,
    ) -> Content {
        Content(
            srd: Self.srd,
            books: books ?? loaded.books.map { $0.pack },
            homebrew: packs,
            edits: edits,
            disabledPacks: disabledPacks ?? loaded.settings.disabledPacks,
            problems: loaded.problems,
        )
    }

    /// Problems that a change would cause, each with what it's in.
    private func newProblems(
        books: [Pack]?,
        packs: [Pack],
        edits: [ContentEdit],
        disabledPacks: [String]? = nil,
        loaded: Snapshot,
    ) -> [String] {
        let known = Set(loaded.content.problems.flatMap { problem in
            problem.issues.map { "\(problem.source) \($0.message)" }
        })
        let content = content(
            books: books,
            packs: packs,
            edits: edits,
            disabledPacks: disabledPacks,
            loaded: loaded,
        )
        return content.problems.flatMap { problem in
            problem.issues.filter { !known.contains("\(problem.source) \($0.message)") }
                .map { "\(problem.source): \($0)" }
        }
    }

    private func write(_ value: some Encodable, file: URL, loaded: Snapshot) throws {
        // Never replaces something that couldn't be read.
        let known = (loaded.books + loaded.packs).map { $0.file } + loaded.edits.map { $0.file }
        let isKnown = known.contains(file)
            || (file == settingsFile && !loaded.problems.contains { $0.source == "settings.json" })
        guard isKnown || !FileManager.default.fileExists(atPath: file.path) else {
            throw ContentError("\(file.lastPathComponent) has problems; fix or move it first")
        }
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(),
            withIntermediateDirectories: true,
        )
        // Writing to a link would replace it.
        try StrictJSON.write(value).write(to: file.resolvingSymlinksInPath(), options: .atomic)
        snapshot = nil
    }
}

/// A pack as the list of them shows it.
struct PackSummary: Encodable, Sendable {
    enum Kind: String, Encodable, Sendable {
        case srd
        case book
        case homebrew
    }

    let id: String
    let name: String
    let author: String?
    let kind: Kind
    /// Nil for the SRD, which is built in.
    let file: String?
    let entryCount: Int
    /// How many of its entries the player changed.
    let editCount: Int
    /// False if the player turned it off.
    let isEnabled: Bool
    /// False if it's off, or has problems.
    let isInUse: Bool
}

struct PackList: Encodable, Sendable {
    /// Where packs are kept.
    let directory: String
    let packs: [PackSummary]
    let problems: [ContentProblem]
}

struct PackImport: Encodable, Sendable {
    let name: String
    /// False if the player has to agree to replace `existing` first.
    let isAdded: Bool
    let existing: String?
}
