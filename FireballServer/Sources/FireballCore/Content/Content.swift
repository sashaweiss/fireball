import Foundation

/// All loaded rules content.
struct Content: Sendable {
    /// The SRD, then homebrew by name. Doesn't include edits.
    let packs: [Pack]
    /// Every pack's entries, with edits applied.
    let entries: [EntryID: Entry]
    /// Edits in use.
    let edits: [EntryID: ContentEdit]
    let problems: [ContentProblem]

    /// `problems` are those already found reading the files.
    init(
        srd: Pack,
        homebrew: [Pack] = [],
        edits: [ContentEdit] = [],
        problems: [ContentProblem] = [],
    ) {
        var problems = problems
        var packs = [srd]
        var pending = homebrew.sorted { ($0.name, $0.id) < ($1.name, $1.id) }

        // Packs can refer to each other, so check each against all the others,
        // until those left are all valid.
        while true {
            var rejected: [ContentProblem] = []
            var accepted: [Pack] = []
            var seen: Set<String> = [srd.id]
            for (index, pack) in pending.enumerated() {
                guard seen.insert(pack.id).inserted else {
                    rejected.append(ContentProblem(source: pack.name, issues: [
                        ContentIssue(path: "id", message: "another pack has the same ID"),
                    ]))
                    continue
                }
                // Earlier packs win when IDs collide.
                let others = [srd] + pending.enumerated()
                    .filter { $0.offset != index }
                    .map { $0.element }
                let earlier = [srd] + pending[..<index]
                let taken = Set(earlier.flatMap { $0.entries.map { $0.id } })
                var known = Self.index(packs: others)
                for entry in pack.entries where !taken.contains(entry.id) {
                    known[entry.id] = nil
                }
                let issues = ContentValidator.issues(pack: pack, otherEntries: known)
                if issues.isEmpty {
                    accepted.append(pack)
                } else {
                    rejected.append(ContentProblem(source: pack.name, issues: issues))
                }
            }
            problems += rejected
            pending = accepted
            if rejected.isEmpty { break }
        }
        packs += pending
        var entries = Self.index(packs: packs)

        var applied: [EntryID: ContentEdit] = [:]
        for edit in edits {
            guard let current = entries[edit.id], applied[edit.id] == nil else {
                problems.append(ContentProblem(source: "Edit to \(edit.entry.name)", issues: [
                    ContentIssue(path: "id", message: "nothing to edit, or edited twice"),
                ]))
                continue
            }
            var others = entries
            others[edit.id] = nil
            var issues = ContentValidator.issues(entry: edit.entry, otherEntries: others)
            if edit.entry.details.kind != current.details.kind {
                issues.append(ContentIssue(path: "details.kind", message: "can't change"))
            }
            guard issues.isEmpty else {
                problems.append(
                    ContentProblem(source: "Edit to \(edit.entry.name)", issues: issues),
                )
                continue
            }
            entries[edit.id] = edit.entry
            applied[edit.id] = edit
        }

        self.packs = packs
        self.entries = entries
        self.edits = applied
        self.problems = problems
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

    private static func index(packs: [Pack]) -> [EntryID: Entry] {
        Dictionary(
            packs.flatMap { $0.entries }.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first },
        )
    }
}

/// Content that couldn't be loaded, and why.
struct ContentProblem: Codable, Equatable, Sendable {
    let source: String
    let issues: [ContentIssue]
}

/// A replacement for a bundled entry.
struct ContentEdit: Codable, Equatable, Sendable {
    /// The entry as it was when edited, to notice when an update changes it.
    let original: Entry
    var entry: Entry

    var id: EntryID { original.id }
}

struct ContentEdits: VersionedFile, Sendable {
    static let currentSchemaVersion = 1

    let schemaVersion: Int
    var edits: [ContentEdit]
}
