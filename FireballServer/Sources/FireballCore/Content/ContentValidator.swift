import Foundation

/// Checks what decoding can't: that IDs are unique, references resolve, and
/// numbers are in range.
struct ContentValidator {
    private let entries: [EntryID: Entry]
    private var issues: [ContentIssue] = []

    static func issues(pack: Pack, otherEntries: [EntryID: Entry]) -> [ContentIssue] {
        var entries = otherEntries
        var duplicates: [ContentIssue] = []
        for (index, entry) in pack.entries.enumerated() {
            if entries.updateValue(entry, forKey: entry.id) != nil {
                duplicates.append(ContentIssue(
                    path: "entries[\(index)].id",
                    message: "'\(entry.id.string)' is already used",
                ))
            }
        }
        var validator = ContentValidator(entries: entries)
        for (index, entry) in pack.entries.enumerated() {
            validator.check(entry: entry, path: "entries[\(index)]")
        }
        return duplicates + validator.issues
    }

    /// Issues with one entry, with paths relative to it.
    static func issues(entry: Entry, otherEntries: [EntryID: Entry]) -> [ContentIssue] {
        var entries = otherEntries
        entries[entry.id] = entry
        var validator = ContentValidator(entries: entries)
        validator.check(entry: entry, path: "")
        return validator.issues.map {
            ContentIssue(path: String($0.path.drop { $0 == "." }), message: $0.message)
        }
    }

    private mutating func report(_ path: String, _ message: String) {
        issues.append(ContentIssue(path: path, message: message))
    }

    // MARK: - Entries

    private mutating func check(entry: Entry, path: String) {
        check(name: entry.name, path: path)
        check(links: entry.text, path: "\(path).text")
        check(details: entry.details, entry: entry, path: "\(path).details")

        var partIDs: Set<PartID> = []
        for (index, scaling) in entry.scaling.enumerated() {
            let path = "\(path).scaling[\(index)]"
            check(id: scaling.id, seen: &partIDs, path: path)
            check(name: scaling.name, path: path)
            if scaling.values.isEmpty { report("\(path).values", "must not be empty") }
            for (level, value) in scaling.values.sorted(by: { $0.key < $1.key }) {
                check(level: level, path: "\(path).values.\(level)")
                if !value.scalings.isEmpty {
                    report("\(path).values.\(level)", "can't refer to another scaling value")
                }
            }
        }
        check(grants: entry.grants, entry: entry, partIDs: &partIDs, path: "\(path).grants")
        if grantsItself(entry.id) { report("\(path).grants", "grants itself") }
    }

    private mutating func check(details: Details, entry: Entry, path: String) {
        switch details {
        case .characterClass(let characterClass):
            if characterClass.hitDie < 1 { report("\(path).hitDie", "must be positive") }
        case .subclass(let subclass):
            check(
                reference: subclass.characterClass,
                kind: .characterClass,
                path: "\(path).class",
            )
        case .species(let species):
            if species.sizes.isEmpty { report("\(path).sizes", "must not be empty") }
        case .weapon(let weapon):
            if let mastery = weapon.mastery {
                check(reference: mastery, kind: .rule, path: "\(path).mastery")
            }
            check(formula: weapon.damage.amount, entry: entry, path: "\(path).damage.amount")
            check(formula: weapon.versatileDamage, entry: entry, path: "\(path).versatileDamage")
        case .spell(let spell):
            if !(0...9).contains(spell.level) { report("\(path).level", "must be 0 to 9") }
        case .background, .feat, .feature, .armor, .gear, .rule:
            break
        }
    }

    // MARK: - Grants

    private mutating func check(
        grants: [LeveledGrant],
        entry: Entry,
        partIDs: inout Set<PartID>,
        path: String,
    ) {
        for (index, leveled) in grants.enumerated() {
            let path = "\(path)[\(index)]"
            if let level = leveled.level { check(level: level, path: "\(path).level") }
            switch leveled.grant {
            case .proficiency, .expertise, .resistance:
                break
            case .modifier(let modifier):
                check(formula: modifier.amount, entry: entry, path: "\(path).amount")
            case .resource(let resource):
                check(id: resource.id, seen: &partIDs, path: path)
                check(name: resource.name, path: path)
                check(formula: resource.maximum, entry: entry, path: "\(path).maximum")
                for (index, recovery) in resource.recovery.enumerated() {
                    check(
                        formula: recovery.amount,
                        entry: entry,
                        path: "\(path).recovery[\(index)].amount",
                    )
                }
            case .action(let action):
                check(id: action.id, seen: &partIDs, path: path)
                check(name: action.name, path: path)
                check(action: action, entry: entry, path: path)
            case .entry(let id):
                check(reference: id, kind: nil, path: "\(path).entry")
            case .choice(let choice):
                check(id: choice.id, seen: &partIDs, path: path)
                check(name: choice.name, path: path)
                check(formula: choice.count, entry: entry, path: "\(path).count")
                check(source: choice.from, entry: entry, partIDs: &partIDs, path: "\(path).from")
            }
        }
    }

    private mutating func check(action: Action, entry: Entry, path: String) {
        for (index, cost) in action.costs.enumerated() {
            let path = "\(path).costs[\(index)]"
            check(formula: cost.amount, entry: entry, path: "\(path).amount")
            if !hasResource(cost.resource, from: entry) {
                report("\(path).resource", "no resource '\(cost.resource.string)'")
            }
        }
        check(formula: action.save?.dc, entry: entry, path: "\(path).save.dc")
        for (index, damage) in action.damage.enumerated() {
            let path = "\(path).damage[\(index)]"
            check(formula: damage.amount, entry: entry, path: "\(path).amount")
            check(formula: damage.perSlotLevel, entry: entry, path: "\(path).perSlotLevel")
        }
        check(formula: action.healing?.amount, entry: entry, path: "\(path).healing.amount")
        check(
            formula: action.healing?.perSlotLevel,
            entry: entry,
            path: "\(path).healing.perSlotLevel",
        )
    }

    private mutating func check(
        source: ChoiceSource,
        entry: Entry,
        partIDs: inout Set<PartID>,
        path: String,
    ) {
        switch source {
        case .entries(let filter):
            let matches = entries.values.contains {
                $0.details.kind == filter.kind
                    && (filter.tag == nil || $0.tags.contains { $0 == filter.tag })
            }
            if !matches { report(path, "matches no entries") }
        case .proficiencies(let proficiencies):
            if proficiencies.isEmpty { report("\(path).proficiencies", "must not be empty") }
        case .abilityScores(let scores):
            if scores.abilities.isEmpty { report("\(path).abilities", "must not be empty") }
            if scores.maximumEach < 1 { report("\(path).maximumEach", "must be positive") }
        case .weaponMasteries(let filter):
            if filter.categories.isEmpty { report("\(path).categories", "must not be empty") }
        case .options(let options):
            if options.isEmpty { report("\(path).options", "must not be empty") }
            for (index, option) in options.enumerated() {
                let path = "\(path).options[\(index)]"
                check(id: option.id, seen: &partIDs, path: path)
                check(name: option.name, path: path)
                check(
                    grants: option.grants,
                    entry: entry,
                    partIDs: &partIDs,
                    path: "\(path).grants",
                )
            }
        }
    }

    // MARK: - Fields

    private mutating func check(name: String, path: String) {
        if name.allSatisfy({ $0.isWhitespace }) { report("\(path).name", "must not be empty") }
    }

    private mutating func check(level: Int, path: String) {
        if !(1...20).contains(level) { report(path, "must be 1 to 20") }
    }

    private mutating func check(id: PartID, seen: inout Set<PartID>, path: String) {
        if !seen.insert(id).inserted {
            report("\(path).id", "'\(id.string)' is already used in this entry")
        }
    }

    private mutating func check(formula: Formula?, entry: Entry, path: String) {
        for reference in formula?.scalings ?? [] {
            let target = reference.entry.map { entries[$0] } ?? entry
            if target?.scaling.contains(where: { $0.id == reference.part }) != true {
                report(path, "no scaling value '\(reference.string)'")
            }
        }
    }

    private mutating func check(reference: EntryID, kind: Details.Kind?, path: String) {
        guard let target = entries[reference] else {
            report(path, "no entry '\(reference.string)'")
            return
        }
        if let kind, target.details.kind != kind {
            report(path, "'\(reference.string)' is not a \(kind.rawValue)")
        }
    }

    /// Links must lead to entries, so packs can't send anyone to a website.
    private mutating func check(links text: String, path: String) {
        for link in text.matches(of: #/\]\(([^)]*)\)/#) {
            let target = String(link.output.1)
            if (try? EntryID(string: target)).flatMap({ entries[$0] }) == nil {
                report(path, "link to unknown entry '\(target)'")
            }
        }
    }

    // MARK: - Lookups

    private func hasResource(_ reference: PartReference, from entry: Entry) -> Bool {
        let target = reference.entry.map { entries[$0] } ?? entry
        return target.map { allGrants($0.grants) }?.contains {
            switch $0 {
            case .resource(let resource): resource.id == reference.part
            default: false
            }
        } ?? false
    }

    /// Includes grants inside a choice's options.
    private func allGrants(_ grants: [LeveledGrant]) -> [Grant] {
        grants.flatMap { leveled -> [Grant] in
            switch leveled.grant {
            case .choice(let choice):
                switch choice.from {
                case .options(let options):
                    [leveled.grant] + options.flatMap { allGrants($0.grants) }
                case .entries, .proficiencies, .abilityScores, .weaponMasteries:
                    [leveled.grant]
                }
            default:
                [leveled.grant]
            }
        }
    }

    private func grantsItself(_ id: EntryID) -> Bool {
        var visited: Set<EntryID> = []
        var pending = [id]
        while let next = pending.popLast() {
            for grant in allGrants(entries[next]?.grants ?? []) {
                guard case .entry(let granted) = grant else { continue }
                if granted == id { return true }
                if visited.insert(granted).inserted { pending.append(granted) }
            }
        }
        return false
    }
}
