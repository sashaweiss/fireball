import Foundation

/// All loaded rules content.
struct Content: Sendable {
    /// The SRD, other books, then homebrew. Doesn't include edits.
    let packs: [Pack]
    /// The packs that aren't homebrew. Changing their entries makes edits.
    let bookIDs: Set<String>
    /// Every pack's entries, with edits applied.
    let entries: [EntryID: Entry]
    /// Edits in use.
    let edits: [EntryID: ContentEdit]
    /// Entries in books and homebrew that the player turned off.
    let turnedOff: [EntryID: Entry]
    let problems: [ContentProblem]

    /// `problems` are those already found reading the files.
    init(
        srd: Pack,
        books: [Pack] = [],
        homebrew: [Pack] = [],
        edits: [ContentEdit] = [],
        disabledPacks: [String] = [],
        problems: [ContentProblem] = [],
    ) {
        let isOff = { (pack: Pack) in disabledPacks.contains(pack.id) }
        let turnedOff = Self.index(packs: (books + homebrew).filter { isOff($0) })
        var problems = problems
        var packs = [srd]
        for group in [books.filter { !isOff($0) }, homebrew.filter { !isOff($0) }] {
            packs += Self.valid(
                packs: group,
                known: packs,
                turnedOff: turnedOff,
                problems: &problems,
            )
        }
        bookIDs = Set(([srd] + books).map { $0.id })

        let unedited = Self.index(packs: packs)
        var applied: [EntryID: ContentEdit] = [:]
        for edit in edits {
            var issues: [ContentIssue] = []
            // Its book is off or isn't here now, but might be back.
            if unedited[edit.id] == nil, Self.isInMissingBook(id: edit.id, packs: packs) { continue }
            if unedited[edit.id]?.details.kind != edit.entry.details.kind {
                issues.append(ContentIssue(path: "original.id", message: "nothing to edit"))
            }
            if edit.entry.id != edit.id {
                issues.append(ContentIssue(path: "entry.id", message: "can't change"))
            }
            if issues.isEmpty {
                applied[edit.id] = edit
            } else {
                problems.append(ContentProblem(edit: edit, issues: issues))
            }
        }
        // Edits can refer to each other too, and break entries that aren't
        // edited.
        while !applied.isEmpty {
            let issues = Self.issues(
                entries: unedited,
                edits: applied,
                turnedOff: turnedOff,
            )
            guard !issues.isEmpty else { break }
            let culprits = applied.keys.filter { issues[$0] != nil }
            let rejected = culprits.isEmpty
                ? applied.keys.filter { id in
                    var others = applied
                    others[id] = nil
                    return Self.issues(
                        entries: unedited,
                        edits: others,
                        turnedOff: turnedOff,
                    ).count < issues.count
                }
                : culprits
            // None is to blame alone, so none can be trusted.
            for id in rejected.isEmpty ? Array(applied.keys) : rejected {
                guard let edit = applied.removeValue(forKey: id) else { continue }
                problems.append(ContentProblem(
                    edit: edit,
                    issues: issues[id] ?? issues.sorted { $0.key.string < $1.key.string }
                        .flatMap { id, issues in
                            issues.map {
                                ContentIssue(path: "\(id.string) \($0.path)", message: $0.message)
                            }
                        },
                ))
            }
        }
        let entries = unedited.merging(applied.mapValues { $0.entry }) { _, edited in edited }

        self.packs = packs
        self.entries = entries
        self.edits = applied
        self.turnedOff = turnedOff
        self.problems = problems
    }

    /// What an entry is called, even if it isn't here.
    func name(id: EntryID) -> String {
        (entries[id] ?? turnedOff[id])?.name ?? id.nameFromID
    }

    func effect(_ reference: PartReference) -> (effect: Effect, entry: Entry)? {
        guard let entry = reference.entry.flatMap({ entries[$0] }) else { return nil }
        return entry.allGrants.lazy.compactMap { grant in
            guard case .effect(let effect) = grant else { return nil }
            return effect.id == reference.part ? (effect, entry) : nil
        }.first
    }

    /// The entry as its pack has it, without any edit.
    func original(id: EntryID) -> Entry? {
        for pack in packs {
            if let entry = pack.entries.first(where: { $0.id == id }) { return entry }
        }
        return nil
    }

    /// Whether an update changed the original since it was edited.
    func isEditOutdated(id: EntryID) -> Bool {
        edits[id].map { $0.original != original(id: id) } ?? false
    }

    // MARK: - Checks

    private static func isInMissingBook(id: EntryID, packs: [Pack]) -> Bool {
        let parts = id.string.split(separator: ":", maxSplits: 1)
        return parts.count == 2 && !packs.contains { $0.id == parts[0] }
    }

    private typealias Rejection = (index: Int, issues: [ContentIssue])

    /// Packs can refer to each other, so this checks each against all the
    /// others, until those left are all valid.
    private static func valid(
        packs: [Pack],
        known: [Pack],
        turnedOff: [EntryID: Entry],
        problems: inout [ContentProblem],
    ) -> [Pack] {
        var pending = packs
        while
            let rejected = invalid(packs: pending, known: known, turnedOff: turnedOff)
            ?? firstClash(packs: pending).map({ [$0] })
        {
            for (index, issues) in rejected {
                problems.append(ContentProblem(source: pending[index].name, issues: issues))
            }
            let indices = Set(rejected.map { $0.index })
            pending = pending.enumerated().filter { !indices.contains($0.offset) }
                .map { $0.element }
        }
        return pending
    }

    /// Packs with issues of their own, or nil if there are none.
    private static func invalid(
        packs: [Pack],
        known knownPacks: [Pack],
        turnedOff: [EntryID: Entry],
    ) -> [Rejection]? {
        let bundled = index(packs: knownPacks)
        let rejected = packs.enumerated().compactMap { index, pack -> Rejection? in
            var others = Self.index(packs: packs.enumerated()
                .filter { $0.offset != index }
                .map { $0.element })
            for entry in pack.entries { others[entry.id] = nil }
            let known = others.merging(bundled) { _, bundled in bundled }
            var issues = ContentValidator.issues(
                pack: pack,
                otherEntries: known,
                turnedOff: turnedOff,
            )
            if knownPacks.contains(where: { $0.id == pack.id }) {
                issues.append(ContentIssue(path: "id", message: "'\(pack.id)' is reserved"))
            }
            return issues.isEmpty ? nil : (index, issues)
        }
        return rejected.isEmpty ? nil : rejected
    }

    /// The first pack that reuses an ID from an earlier one.
    private static func firstClash(packs: [Pack]) -> Rejection? {
        var packNames: [String: String] = [:]
        var entryPacks: [EntryID: String] = [:]
        for (index, pack) in packs.enumerated() {
            var issues: [ContentIssue] = []
            if let other = packNames.updateValue(pack.name, forKey: pack.id) {
                issues.append(ContentIssue(path: "id", message: "'\(other)' has the same ID"))
            }
            for (index, entry) in pack.entries.enumerated() {
                if let other = entryPacks.updateValue(pack.name, forKey: entry.id) {
                    issues.append(ContentIssue(
                        path: "entries[\(index)].id",
                        message: "'\(entry.id.string)' is already used by '\(other)'",
                    ))
                }
            }
            if !issues.isEmpty { return (index, issues) }
        }
        return nil
    }

    private static func issues(
        entries: [EntryID: Entry],
        edits: [EntryID: ContentEdit],
        turnedOff: [EntryID: Entry],
    ) -> [EntryID: [ContentIssue]] {
        ContentValidator.issues(
            entries: entries.merging(edits.mapValues { $0.entry }) { _, edited in edited },
            turnedOff: turnedOff,
        )
    }

    private static func index(packs: [Pack]) -> [EntryID: Entry] {
        Dictionary(
            packs.flatMap { $0.entries }.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first },
        )
    }
}

/// The player's settings, in `settings.json`.
struct Settings: VersionedFile, Sendable {
    static let currentSchemaVersion = 1

    let schemaVersion: Int
    /// IDs of books and homebrew packs that are installed, but turned off.
    var disabledPacks: [String]

    init() {
        schemaVersion = Self.currentSchemaVersion
        disabledPacks = []
    }
}

/// Content that couldn't be loaded, and why.
struct ContentProblem: Codable, Equatable, Sendable {
    let source: String
    let issues: [ContentIssue]

    init(source: String, issues: [ContentIssue]) {
        self.source = source
        self.issues = issues
    }

    init(edit: ContentEdit, issues: [ContentIssue]) {
        self.init(source: "Edit to \(edit.original.name)", issues: issues)
    }
}

/// A replacement for a bundled entry. Kept in its own file, so reverting one is
/// deleting it.
struct ContentEdit: VersionedFile, Equatable, Sendable {
    static let currentSchemaVersion = 1

    let schemaVersion: Int
    /// The entry as it was when edited, to notice when an update changes it.
    let original: Entry
    var entry: Entry

    init(original: Entry, entry: Entry) {
        schemaVersion = Self.currentSchemaVersion
        self.original = original
        self.entry = entry
    }

    var id: EntryID { original.id }
}
