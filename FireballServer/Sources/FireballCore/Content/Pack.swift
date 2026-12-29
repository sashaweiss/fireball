import Foundation

/// A set of rules content: the SRD, another book, or homebrew.
struct Pack: VersionedFile, Equatable, Sendable {
    let schemaVersion: Int
    /// A UUID for what's made here. Books usually have a short name that their
    /// entries' IDs start with, such as `srd`.
    let id: String
    var name: String
    var author: String?
    /// The author's own, such as `1.2`. Only shown.
    var version: String?
    var license: String?
    /// Credit the license requires, shown as written.
    var attribution: String?
    var entries: [Entry]

    init(id: String, name: String, entries: [Entry] = []) {
        schemaVersion = Schema.currentVersion
        self.id = id
        self.name = name
        self.entries = entries
    }

    /// Reads and validates a pack, which may refer to `otherEntries` from
    /// other packs. Throws a `ContentError` if anything is wrong.
    static func read(data: Data, otherEntries: [EntryID: Entry] = [:]) throws -> Pack {
        let pack = try StrictJSON.read(Pack.self, data: data)
        let issues = ContentValidator.issues(pack: pack, otherEntries: otherEntries)
        guard issues.isEmpty else { throw ContentError(issues: issues) }
        return pack
    }
}

/// One piece of rules content, such as an item, a class, or a feature.
struct Entry: Codable, Equatable, Sendable {
    let id: EntryID
    var name: String
    /// Markdown. Links to other entries use their IDs as the target.
    var text: String
    var details: Details
    /// For choices to filter by, such as `fighting-style` or `wizard-spell`.
    var tags: [String]
    var scaling: [Scaling]
    var grants: [LeveledGrant]
    /// The lowest level at which a choice offers this, as for `LeveledGrant`.
    var minimumLevel: Int?
    /// Features that a character with this one doesn't get, and copies of them.
    var replaces: [EntryID]
    /// What this is a copy of, then what that was a copy of, and so on. For a
    /// character who has this and not those, it stands in for them: a copy of
    /// Ki is what features that spend Ki use.
    var copiedFrom: [EntryID]

    /// A feature that only has grants.
    init(id: EntryID, name: String, grants: [LeveledGrant]) {
        self.id = id
        self.name = name
        text = ""
        details = .classFeature(ClassFeature())
        tags = []
        scaling = []
        self.grants = grants
        replaces = []
        copiedFrom = []
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(EntryID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        text = try container.decode(String.self, forKey: .text)
        details = try container.decode(Details.self, forKey: .details)
        tags = try container.decodeList(.tags)
        scaling = try container.decodeList(.scaling)
        grants = try container.decodeList(.grants)
        minimumLevel = try container.decodeIfPresent(Int.self, forKey: .minimumLevel)
        replaces = try container.decodeList(.replaces)
        copiedFrom = try container.decodeList(.copiedFrom)
    }

    /// Whether it has something that others can refer to by this ID.
    func hasPart(_ id: PartID) -> Bool {
        scaling.contains { $0.id == id } || allGrants.contains {
            switch $0 {
            case .resource(let resource): resource.id == id
            case .effect(let effect): effect.id == id
            default: false
            }
        }
    }

    struct FoundEffect {
        let effect: Effect
        /// The effects it's inside, which it needs to be on.
        let enclosing: [PartID]
        /// The level that the entry gives it at.
        let level: Int
    }

    func effect(_ id: PartID) -> FoundEffect? {
        Self.effect(id, in: grants, enclosing: [], level: 1)
    }

    private static func effect(
        _ id: PartID,
        in grants: [LeveledGrant],
        enclosing: [PartID],
        level: Int,
    ) -> FoundEffect? {
        for leveled in grants {
            let level = max(level, leveled.usesCharacterLevel ? 1 : leveled.level ?? 1)
            let inner: [LeveledGrant]
            var enclosing = enclosing
            switch leveled.grant {
            case .effect(let effect):
                if effect.id == id {
                    return FoundEffect(effect: effect, enclosing: enclosing, level: level)
                }
                inner = effect.grants
                enclosing.append(effect.id)
            case .choice(let choice):
                guard case .options(let options) = choice.from else { continue }
                inner = options.flatMap { $0.grants }
            default: continue
            }
            let found = Self.effect(id, in: inner, enclosing: enclosing, level: level)
            if let found { return found }
        }
        return nil
    }

    var subject: ContentIssue.Subject {
        ContentIssue.Subject(name: name, kind: details.kind.rawValue)
    }

    /// Includes grants inside effects and choices' options.
    var allGrants: [Grant] { Self.allGrants(grants) }

    static func allGrants(_ grants: [LeveledGrant]) -> [Grant] {
        grants.flatMap { leveled -> [Grant] in
            switch leveled.grant {
            case .effect(let effect):
                [leveled.grant] + allGrants(effect.grants)
            case .choice(let choice):
                switch choice.from {
                case .options(let options):
                    [leveled.grant] + options.flatMap { allGrants($0.grants) }
                case .entries, .proficiencies, .expertise, .spellcastingAbility, .abilityScores:
                    [leveled.grant]
                }
            default:
                [leveled.grant]
            }
        }
    }
}

// MARK: -

extension Entry {
    /// The part of the text about one of its options, which starts with the
    /// name in bold: "**Bear.** While raging, ..." is for "Bear" and "Bear
    /// Aspect".
    func text(option name: String) -> String? {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        let start = lines.firstIndex { line in
            guard let title = Self.boldTitle(line) else { return false }
            return name == title || name.hasPrefix("\(title) ")
        }
        guard let start else { return nil }
        let isListItem = lines[start].hasPrefix("- ")
        let rest = lines[(start + 1)...].prefix { line in
            Self.boldTitle(line) == nil && !line.hasPrefix("#")
                && !(isListItem && (line.isEmpty || line.hasPrefix("- ")))
        }
        let part = ([lines[start].dropFirst(isListItem ? 2 : 0)] + rest).joined(separator: "\n")
        return part.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The bold words that a line starts with, without a period.
    private static func boldTitle(_ line: Substring) -> String? {
        line.prefixMatch(of: #/(?:- )?\*{2,3}([^*]+?)[.:]?\*{2,3}/#).map { String($0.output.1) }
    }
}

/// A value that changes with level, like a column in a class table. Formulas
/// read it with `scale(id)`.
struct Scaling: Codable, Equatable, Sendable {
    let id: PartID
    var name: String
    /// Keyed by the level each value starts at. Levels count as they do for
    /// `LeveledGrant`.
    var values: [Int: Formula]
    /// Whether the levels are always the character's.
    var usesCharacterLevel: Bool

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(PartID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        values = try container.decode([Int: Formula].self, forKey: .values)
        usesCharacterLevel = try container.decodeFlag(.usesCharacterLevel)
    }
}
