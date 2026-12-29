import Foundation

/// All loaded rules content.
struct Content: Sendable {
    /// The SRD, other books, then homebrew. Those that need later ones are last.
    let packs: [Pack]
    /// The packs in use that aren't homebrew, whose entries can't be changed.
    let bookIDs: Set<String>
    /// Every pack's entries.
    let entries: [EntryID: Entry]
    /// In no particular order.
    let entriesByKind: [Details.Kind: [Entry]]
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
        func check(_ packs: [CheckedPack], known: [Pack]) -> [CheckedPack] {
            Self.check(packs: packs, known: known, turnedOff: turnedOff)
        }
        // Books come first, then homebrew. Any that need others that came later
        // can't break those.
        let sound = check(
            books.filter { !isOff($0) }.map { (pack: $0, isBook: true, problem: nil) },
            known: [srd],
        )
        let own = check(
            homebrew.filter { !isOff($0) }.map { (pack: $0, isBook: false, problem: nil) },
            known: [srd] + sound.filter { $0.problem == nil }.map { $0.pack },
        )
        let valid = (sound + own).filter { $0.problem == nil }
        let rest = check(
            (sound + own).filter { $0.problem != nil },
            known: [srd] + valid.map { $0.pack },
        )

        let used = valid + rest.filter { $0.problem == nil }
        let packs = [srd] + used.map { $0.pack }
        bookIDs = Set([srd.id] + used.filter { $0.isBook }.map { $0.pack.id })
        let problems = problems + rest.compactMap { $0.problem }

        entries = Self.index(packs: packs)
        entriesByKind = Dictionary(grouping: entries.values) { $0.details.kind }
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
        guard
            let entry = reference.entry.flatMap({ entries[$0] }),
            let effect = entry.effect(reference.part)?.effect
        else { return nil }
        return (effect, entry)
    }

    // MARK: - Checks

    private typealias Rejection = (index: Int, issues: [ContentIssue])

    /// `problem` is nil if it's valid.
    private typealias CheckedPack = (pack: Pack, isBook: Bool, problem: ContentProblem?)

    /// Packs can refer to each other, so this checks each against all the
    /// others, until those left are all valid. Those that had a problem before
    /// and still do keep it.
    private static func check(
        packs: [CheckedPack],
        known: [Pack],
        turnedOff: [EntryID: Entry],
    ) -> [CheckedPack] {
        var pending = Array(packs.indices)
        var problems: [Int: ContentProblem] = [:]
        while
            let rejected = invalid(
                packs: pending.map { packs[$0].pack },
                known: known,
                turnedOff: turnedOff,
            ) ?? firstClash(packs: pending.map { packs[$0].pack }).map({ [$0] })
        {
            for (index, issues) in rejected {
                let source = packs[pending[index]].pack.name
                problems[pending[index]] = ContentProblem(source: source, issues: issues)
            }
            pending.removeAll { problems[$0] != nil }
        }
        return packs.enumerated().map { index, item in
            let problem = problems[index].map { item.problem ?? $0 }
            return (pack: item.pack, isBook: item.isBook, problem: problem)
        }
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
            if !issues.isEmpty {
                return (index, issues.map { issue in issue.inEntry { pack.entries[$0].subject } })
            }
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
    let schemaVersion: Int
    /// IDs of books and homebrew packs that are installed, but turned off.
    var disabledPacks: [String]

    init() {
        schemaVersion = Schema.currentVersion
        disabledPacks = []
    }
}

/// Content that couldn't be loaded, and why.
struct ContentProblem: Codable, Equatable, Sendable {
    let source: String
    let issues: [ContentIssue]
}
