import Foundation

/// An entry in the content list, without its text and grants.
struct EntrySummary: Encodable {
    struct Part: Encodable {
        let id: PartID
        let name: String
    }

    let id: EntryID
    let name: String
    let kind: Details.Kind
    let tags: [String]
    let pack: String
    let packID: String
    let isHomebrew: Bool
    /// The classes, feats, and so on that give a feature.
    let sources: [Sheet.Reference]
    let spellLevel: Int?
    let minimumLevel: Int?
    /// Features that this one replaces, if they're here.
    let replaces: [Sheet.Reference]
    /// For a class, the levels at which most of its subclasses give features.
    let subclassLevels: [Int]?
    /// For a subclass, its class.
    let subclassOf: EntryID?
    /// For an item, what it's a kind of. Differs from `kind` for a variant.
    let itemKind: Variant.Bases.Kind?
    let isMagic: Bool
    /// What other entries can refer to.
    let resources: [Part]
    let effects: [Part]
    let scaling: [Part]
}

struct ContentSummary: Encodable {
    /// Credit that packs' licenses require.
    let attributions: [String]
    let entries: [EntrySummary]
    let problems: [ContentProblem]
    /// Entries that have problems, which can be opened and fixed.
    let broken: [Sheet.Reference]

    init(content: Content, rejected: [RejectedEntry]) {
        var sources: [EntryID: [EntryID: String]] = [:]
        for entry in content.entries.values {
            for grant in entry.allGrants {
                switch grant {
                case .entry(let id): sources[id, default: [:]].updateValue(entry.name, forKey: entry.id)
                default: break
                }
            }
        }
        let subclassLevels = Self.subclassLevels(content: content)
        entries = content.packs.flatMap { pack in
            pack.entries.map { entry in
                let grants = entry.allGrants
                return EntrySummary(
                    id: entry.id,
                    name: entry.name,
                    kind: entry.details.kind,
                    tags: entry.tags,
                    pack: pack.name,
                    packID: pack.id,
                    isHomebrew: !content.bookIDs.contains(pack.id),
                    sources: entry.details.kind.isFeature ? (sources[entry.id] ?? [:])
                        .map { Sheet.Reference(id: $0.key, name: $0.value) }
                        .sorted { ($0.name, $0.id.string) < ($1.name, $1.id.string) } : [],
                    spellLevel: entry.details.spell?.level,
                    minimumLevel: entry.minimumLevel,
                    replaces: entry.replaces.compactMap { id in
                        content.entries[id].map { Sheet.Reference(id: id, name: $0.name) }
                    },
                    subclassLevels: subclassLevels[entry.id],
                    subclassOf: entry.details.subclassOf,
                    itemKind: entry.details.itemKind,
                    isMagic: entry.details.item?.rarity != nil,
                    resources: grants.compactMap {
                        switch $0 {
                        case .resource(let part): EntrySummary.Part(id: part.id, name: part.name)
                        default: nil
                        }
                    },
                    effects: grants.compactMap {
                        switch $0 {
                        case .effect(let part): EntrySummary.Part(id: part.id, name: part.name)
                        default: nil
                        }
                    },
                    scaling: entry.scaling.map { EntrySummary.Part(id: $0.id, name: $0.name) },
                )
            }
        }
        // A copy of a pack has the same one.
        var seen: Set<String> = []
        attributions = content.packs.compactMap { $0.attribution }
            .filter { seen.insert($0).inserted }
        problems = content.problems
        broken = rejected.filter { !$0.issues.isEmpty }
            .map { Sheet.Reference(id: $0.entry.id, name: $0.entry.name) }
    }

    private static func subclassLevels(content: Content) -> [EntryID: [Int]] {
        var levels: [EntryID: [Set<Int>]] = [:]
        for entry in content.entries.values {
            guard case .subclass(let subclass) = entry.details else { continue }
            levels[subclass.characterClass, default: []].append(Set(entry.grants.compactMap {
                guard
                    case .entry(let id) = $0.grant,
                    content.entries[id]?.details.kind.isFeature == true
                else { return nil }
                return $0.level
            }))
        }
        return levels.mapValues { subclasses in
            (1...20).filter { level in
                subclasses.count { $0.contains(level) } * 2 >= subclasses.count
            }
        }
    }
}

/// The names that forms offer.
struct VocabularySummary: Encodable {
    struct Option: Encodable {
        let value: String
        let name: String
    }

    let stats = Stat.all.map { Option(value: $0.string, name: $0.name) }
    let rolls = D20Test.all.map { Option(value: $0.string, name: $0.name) }
    let proficiencies: [Option]
    /// Uses that features share.
    let pools: [Option]

    init(content: Content) {
        // Tools and languages are whatever the content mentions.
        var all = Set(Proficiency.standard + [.language("Common")])
        var pools: [String: String] = [:]
        for grant in content.entries.values.flatMap({ $0.allGrants }) {
            switch grant {
            case .proficiency(let proficiency), .expertise(let proficiency):
                all.insert(proficiency)
            case .choice(let choice):
                switch choice.from {
                case .proficiencies(let list), .expertise(let list): all.formUnion(list)
                default: break
                }
            case .resource(let resource):
                // The same one every time, if they're called different things.
                guard let key = resource.pool?.key.string else { continue }
                pools[key] = min(pools[key] ?? resource.name, resource.name)
            default: break
            }
        }
        self.pools = pools.map { Option(value: $0.key, name: $0.value) }.sorted { $0.name < $1.name }
        for entry in content.entries.values where entry.tags.contains("tool") {
            all.insert(.tool(entry.name))
        }
        proficiencies = all.map { Option(value: $0.string, name: $0.name) }
            .sorted { ($0.name, $0.value) < ($1.name, $1.value) }
    }
}
