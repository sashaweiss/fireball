import Foundation

/// All loaded rules content.
struct Content: Sendable {
    /// The SRD, other books, then homebrew.
    let packs: [Pack]
    /// The packs that aren't homebrew, whose entries can't be changed.
    let bookIDs: Set<String>
    /// Every pack's entries.
    let entries: [EntryID: Entry]
    /// Entries in books and homebrew that the player turned off.
    let turnedOff: [EntryID: Entry]
    let problems: [ContentProblem]

    /// `problems` are those already found reading the files.
    init(
        srd: Pack,
        books: [Pack] = [],
        homebrew: [Pack] = [],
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

        entries = Self.index(packs: packs)
        self.packs = packs
        self.turnedOff = turnedOff
        self.problems = problems
    }

    /// What an entry is called, even if it isn't here.
    func name(id: EntryID) -> String {
        (entries[id] ?? turnedOff[id])?.name ?? id.nameFromID
    }

    func resource(_ reference: PartReference) -> Resource? {
        reference.entry.flatMap { entries[$0] }?.allGrants.lazy.compactMap { grant in
            guard case .resource(let resource) = grant else { return nil }
            return resource.id == reference.part ? resource : nil
        }.first
    }

    func effect(_ reference: PartReference) -> (effect: Effect, entry: Entry)? {
        guard let entry = reference.entry.flatMap({ entries[$0] }) else { return nil }
        return entry.allGrants.lazy.compactMap { grant in
            guard case .effect(let effect) = grant else { return nil }
            return effect.id == reference.part ? (effect, entry) : nil
        }.first
    }

    // MARK: - Checks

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
}
