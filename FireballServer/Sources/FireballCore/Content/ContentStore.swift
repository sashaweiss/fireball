import Foundation

/// An entry that was read, but can't be used.
struct RejectedEntry: Sendable {
    let entry: Entry
    let pack: String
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
        let books: [Pack]
        /// What could be read, even if it isn't used.
        let packs: [(file: URL, pack: Pack)]
        let edits: [(file: URL, edit: ContentEdit)]
        /// From reading the files.
        let problems: [ContentProblem]
        let content: Content

        func pack(entry: EntryID) -> (file: URL, pack: Pack)? {
            packs.first { $0.pack.entries.contains { $0.id == entry } }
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

    /// The current content. Reads the files again if any have changed.
    func content() -> Content { load().content }

    func rejected() -> [RejectedEntry] {
        let loaded = load()
        guard !loaded.content.problems.isEmpty else { return [] }
        let all = loaded.allEntries
        let issues = { (entry: Entry) in
            ContentValidator.issues(entry: entry, otherEntries: all)
        }
        let edits = loaded.edits.map { $0.edit }.compactMap { edit -> RejectedEntry? in
            guard
                loaded.content.edits[edit.id] == nil,
                edit.entry.id == edit.id,
                let original = loaded.content.original(id: edit.id)
            else { return nil }
            return RejectedEntry(
                entry: edit.entry,
                pack: loaded.content.packs.first { $0.entries.contains(original) }?.name ?? "",
                original: original,
                issues: issues(edit.entry),
            )
        }
        let homebrew = loaded.packs.flatMap { _, pack in
            pack.entries.filter { loaded.content.entries[$0.id] == nil }.map {
                RejectedEntry(entry: $0, pack: pack.name, original: nil, issues: issues($0))
            }
        }
        return edits + homebrew
    }

    private func load() -> Snapshot {
        let bookFiles = files(directory: booksDirectory)
        let packFiles = files(directory: packsDirectory)
        let editFiles = files(directory: editsDirectory)
        let files = packFiles.merging(editFiles) { first, _ in first }
            .merging(bookFiles) { first, _ in first }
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
        let books = read(Pack.self, files: bookFiles).map { $0.1 }.filter { $0.id != Self.srd.id }
        let packs = read(Pack.self, files: packFiles)
        let edits = read(ContentEdit.self, files: editFiles)
        let content = Content(
            srd: Self.srd,
            books: books,
            homebrew: packs.map { $0.1 },
            edits: edits.map { $0.1 },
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

    // MARK: - Changes

    /// Adds an entry to the homebrew pack.
    func add(_ entry: Entry) throws {
        let loaded = load()
        guard loaded.content.entries[entry.id] == nil else {
            throw ContentError("'\(entry.id.string)' is already used")
        }
        // Some disks ignore case.
        let file = loaded.files.keys.first {
            $0.deletingLastPathComponent().lastPathComponent == "packs"
                && $0.lastPathComponent.lowercased() == "homebrew.json"
        } ?? packsDirectory.appendingPathComponent("homebrew.json")
        var pack = loaded.packs.first { $0.file == file }?.pack
            ?? Pack(id: UUID().uuidString, name: "Homebrew")
        pack.entries.append(entry)
        try save(pack: pack, file: file, entry: entry, loaded: loaded)
    }

    /// Changes an entry: in place if it's homebrew, and as an edit if it's
    /// bundled.
    func update(_ entry: Entry) throws {
        let loaded = load()
        let homebrew = loaded.pack(entry: entry.id)?.pack.entries.first { $0.id == entry.id }
        guard let current = loaded.content.original(id: entry.id) ?? homebrew else {
            throw Self.notFound
        }
        guard current.details.kind == entry.details.kind else {
            throw ContentError("an entry's kind can't change")
        }
        if let (file, existing) = loaded.pack(entry: entry.id) {
            var pack = existing
            pack.entries = pack.entries.map { $0.id == entry.id ? entry : $0 }
            try save(pack: pack, file: file, entry: entry, loaded: loaded)
            return
        }
        guard current != entry else {
            try revert(id: entry.id)
            return
        }
        let edit = ContentEdit(original: current, entry: entry)
        let edits = loaded.edits.map { $0.edit }.filter { $0.id != entry.id } + [edit]
        try check(entry: entry, packs: loaded.packs.map { $0.pack }, edits: edits, loaded: loaded)
        let name = entry.id.string.replacingOccurrences(of: ":", with: "_")
            .replacingOccurrences(of: "/", with: "__")
        let file = loaded.edits.first { $0.edit.id == entry.id }?.file
            ?? editsDirectory.appendingPathComponent("\(name).json")
        try write(edit, file: file, loaded: loaded)
    }

    /// Goes back to a bundled entry's original.
    func revert(id: EntryID) throws {
        let loaded = load()
        let files = loaded.edits.filter { $0.edit.id == id }.map { $0.file }
        let edits = loaded.edits.map { $0.edit }.filter { $0.id != id }
        try check(entry: nil, packs: loaded.packs.map { $0.pack }, edits: edits, loaded: loaded)
        for file in files { try FileManager.default.removeItem(at: file) }
        snapshot = nil
    }

    /// Deletes a homebrew entry that no other entry uses.
    func delete(id: EntryID) throws {
        let loaded = load()
        guard let (file, existing) = loaded.pack(entry: id) else { throw Self.notFound }
        var pack = existing
        let users = try loaded.content.entries.values.filter { entry in
            guard entry.id != id else { return false }
            return try String(decoding: StrictJSON.write(entry), as: UTF8.self)
                .contains(id.string)
        }
        guard users.isEmpty else {
            let names = users.map { $0.name }.sorted().formatted(.list(type: .and))
            throw ContentError("\(names) still \(users.count == 1 ? "uses" : "use") this")
        }
        pack.entries.removeAll { $0.id == id }
        try save(pack: pack, file: file, entry: nil, loaded: loaded)
    }

    private static let notFound = ContentError("no such entry")

    private func save(pack: Pack, file: URL, entry: Entry?, loaded: Snapshot) throws {
        let packs = loaded.packs.filter { $0.file != file }.map { $0.pack } + [pack]
        try check(entry: entry, packs: packs, edits: loaded.edits.map { $0.edit }, loaded: loaded)
        try write(pack, file: file, loaded: loaded)
    }

    /// Rejects changes to an entry that has issues, or that would break
    /// anything that works now.
    private func check(
        entry: Entry?,
        packs: [Pack],
        edits: [ContentEdit],
        loaded: Snapshot,
    ) throws {
        // Its pack might need several entries fixed, one at a time.
        let isRepair = entry.map {
            loaded.content.entries[$0.id] == nil && loaded.allEntries[$0.id] != nil
        } ?? false
        if let entry {
            let issues = ContentValidator.issues(
                entry: entry,
                otherEntries: isRepair ? loaded.allEntries : loaded.content.entries,
            )
            guard issues.isEmpty else { throw ContentError(issues: issues) }
        }
        let content = Content(
            srd: Self.srd,
            books: loaded.books,
            homebrew: packs,
            edits: edits,
            problems: loaded.problems,
        )
        let known = Set(loaded.content.problems.flatMap { problem in
            problem.issues.map { "\(problem.source) \($0.message)" }
        })
        let broken = content.problems.flatMap { problem in
            problem.issues.filter { !known.contains("\(problem.source) \($0.message)") }.map {
                ContentIssue(path: "", message: "this would break \(problem.source): \($0)")
            }
        }
        guard broken.isEmpty else { throw ContentError(issues: broken) }
        // The rest of its pack might have problems.
        guard isRepair || entry.map({ content.entries[$0.id] == $0 }) ?? true else {
            throw ContentError("the pack this belongs to has problems; fix those first")
        }
    }

    private func write(_ value: some Encodable, file: URL, loaded: Snapshot) throws {
        // Never replaces something that couldn't be read.
        let isKnown = (loaded.packs.map { $0.file } + loaded.edits.map { $0.file })
            .contains(file)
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
