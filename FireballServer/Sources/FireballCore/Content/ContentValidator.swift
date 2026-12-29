import Foundation

/// Checks what decoding can't: that IDs are unique, references resolve, and
/// numbers are in range.
struct ContentValidator {
    private let entries: [EntryID: Entry]
    /// The books that are here, by the start of their entries' IDs.
    private let books: Set<Substring>
    /// Entries that exist, but are turned off.
    private let turnedOff: [EntryID: Entry]
    /// In feet.
    private let distances = 0...1_000_000
    private let bonuses = -100...100
    private var issues: [ContentIssue] = []

    private init(entries: [EntryID: Entry], turnedOff: [EntryID: Entry]) {
        self.entries = entries
        self.turnedOff = turnedOff
        books = Set(entries.keys.compactMap { Self.book(id: $0) })
    }

    static func issues(
        pack: Pack,
        otherEntries: [EntryID: Entry],
        turnedOff: [EntryID: Entry] = [:],
    ) -> [ContentIssue] {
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
        var validator = ContentValidator(entries: entries, turnedOff: turnedOff)
        for (index, entry) in pack.entries.enumerated() {
            let parts = entry.id.string.split(separator: ":", maxSplits: 1)
            let isAnothers = parts.count == 2 && parts[0] != pack.id
            if isAnothers || entry.id == ActiveGrants.ownID {
                validator.report("entries[\(index)].id", "'\(entry.id.string)' is reserved")
            }
            validator.check(entry: entry, path: "entries[\(index)]")
        }
        return (duplicates + validator.issues).map { issue in
            issue.inEntry { pack.entries[$0].subject }
        }
    }

    /// Issues with one entry, with paths relative to it.
    static func issues(
        entry: Entry,
        otherEntries: [EntryID: Entry],
        turnedOff: [EntryID: Entry] = [:],
    ) -> [ContentIssue] {
        var entries = otherEntries
        entries[entry.id] = entry
        var validator = ContentValidator(entries: entries, turnedOff: turnedOff)
        validator.check(entry: entry, path: "")
        return validator.issues.map {
            ContentIssue(path: String($0.path.drop { $0 == "." }), message: $0.message)
        }
    }

    /// Issues with entries that only refer to each other.
    static func issues(
        entries: [EntryID: Entry],
        turnedOff: [EntryID: Entry] = [:],
    ) -> [EntryID: [ContentIssue]] {
        var validator = ContentValidator(entries: entries, turnedOff: turnedOff)
        return entries.compactMapValues { entry in
            validator.issues = []
            validator.check(entry: entry, path: "entry")
            return validator.issues.isEmpty ? nil : validator.issues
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

        if let level = entry.minimumLevel { check(level: level, path: "\(path).minimumLevel") }
        for (index, id) in entry.replaces.enumerated() {
            let path = "\(path).replaces[\(index)]"
            check(reference: id, kind: nil, path: path)
            if id == entry.id { report(path, "can't be itself") }
            if entries[id]?.details.kind.isFeature == false { report(path, "must be a feature") }
        }

        var partIDs: Set<PartID> = []
        for (index, scaling) in entry.scaling.enumerated() {
            let path = "\(path).scaling[\(index)]"
            check(id: scaling.id, seen: &partIDs, path: path)
            check(name: scaling.name, path: path)
            if scaling.values.isEmpty { report("\(path).values", "must not be empty") }
            for (level, value) in scaling.values.sorted(by: { $0.key < $1.key }) {
                check(level: level, path: "\(path).values.\(level)")
                check(
                    formula: value,
                    use: .scaling,
                    entry: entry,
                    path: "\(path).values.\(level)",
                )
            }
        }
        check(grants: entry.grants, entry: entry, partIDs: &partIDs, path: "\(path).grants")
        if grantsItself(entry.id) { report("\(path).grants", "grants itself") }
    }

    private mutating func check(details: Details, entry: Entry, path: String) {
        switch details {
        case .characterClass(let characterClass):
            check(characterClass.hitDie, 1...100, path: "\(path).hitDie")
            check(equipment: characterClass.startingEquipment, path: path)
        case .background(let background):
            check(equipment: background.startingEquipment, path: path)
        case .variant(let variant):
            check(variant.magicBonus, bonuses, path: "\(path).magicBonus")
            check(
                formula: variant.extraMagicBonus,
                use: .number,
                entry: entry,
                path: "\(path).extraMagicBonus",
            )
            if
                !hasEntry(where: { variant.bases.matches($0) }),
                !variant.bases.items.contains(where: { isAbsent($0) })
            {
                report("\(path).bases", "matches no items")
            }
            for (index, item) in variant.bases.items.enumerated() {
                check(reference: item, kind: nil, path: "\(path).bases.items[\(index)]")
            }
        case .subclass(let subclass):
            check(
                reference: subclass.characterClass,
                kind: .characterClass,
                path: "\(path).class",
            )
        case .race(let race):
            if race.sizes.isEmpty { report("\(path).sizes", "must not be empty") }
            check(race.speed, distances, path: "\(path).speed")
        case .subrace(let subrace):
            check(reference: subrace.race, kind: .race, path: "\(path).race")
        case .weapon(let weapon):
            check(
                formula: weapon.damage.amount,
                use: .roll,
                entry: entry,
                path: "\(path).damage.amount",
            )
            check(
                formula: weapon.versatileDamage,
                use: .roll,
                entry: entry,
                path: "\(path).versatileDamage",
            )
            check(weapon.distance?.normal, distances, path: "\(path).distance.normal")
            check(weapon.distance?.long, distances, path: "\(path).distance.long")
            check(weapon.magicBonus, bonuses, path: "\(path).magicBonus")
        case .armor(let armor):
            check(armor.armorClass, 0...100, path: "\(path).armorClass")
            check(armor.strengthRequirement, 1...30, path: "\(path).strengthRequirement")
            check(armor.magicBonus, bonuses, path: "\(path).magicBonus")
        case .spell(let spell):
            check(spell.level, 0...9, path: "\(path).level")
        case .feat, .classFeature:
            let prerequisites = details.prerequisites
            check(prerequisites?.minimumScore, 1...30, path: "\(path).prerequisites.minimumScore")
            for (index, id) in (prerequisites?.entries ?? []).enumerated() {
                check(reference: id, kind: nil, path: "\(path).prerequisites.entries[\(index)]")
            }
        case .racialTrait, .backgroundFeature, .gear, .rule:
            break
        }
        if let item = details.item {
            let path = details.kind == .gear ? path : "\(path).item"
            if let weight = item.weight, !(0...1_000_000).contains(weight) {
                report("\(path).weight", "must be 0 to 1000000")
            }
            check(item.costInCopper, 0...1_000_000_000, path: "\(path).costInCopper")
        }
    }

    private mutating func check(equipment: [EquipmentChoice], path: String) {
        for (index, choice) in equipment.enumerated() {
            let path = "\(path).startingEquipment[\(index)]"
            if choice.options.isEmpty { report("\(path).options", "must not be empty") }
            check(options: choice.options, path: path)
        }
    }

    private mutating func check(options: [Equipment], path: String) {
        for (index, option) in options.enumerated() {
            let path = "\(path).options[\(index)]"
            for (index, pick) in option.picks.enumerated() {
                let path = "\(path).picks[\(index)]"
                check(name: pick.name, path: path)
                check(pick.quantity, 1...1_000_000, path: "\(path).quantity")
                if !hasEntry(where: { $0.details.item != nil && pick.from.matches($0) }) {
                    report("\(path).from", "matches no items")
                }
            }
            check(option.copper, 0...1_000_000_000, path: "\(path).copper")
            for (index, item) in option.items.enumerated() {
                let path = "\(path).items[\(index)]"
                check(item.quantity, 1...1_000_000, path: "\(path).quantity")
                check(item: item.item, path: "\(path).item")
            }
        }
    }

    private mutating func check(item: EntryID, path: String) {
        if let entry = entries[item], entry.details.item == nil {
            report(path, "'\(item.string)' is not an item")
        } else {
            check(reference: item, kind: nil, path: path)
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
            if leveled.grant.situationalUse == nil {
                let message = "can only depend on the level"
                if leveled.isSituational { report("\(path).isSituational", message) }
                if !leveled.conditions.isEmpty { report("\(path).conditions", message) }
            }
            switch leveled.grant {
            case .proficiency, .expertise, .resistance, .immunity, .conditionImmunity,
                 .rollMode:
                break
            case .rollBonus(let bonus):
                check(formula: bonus.amount, use: .roll, entry: entry, path: "\(path).amount")
            case .rollMinimum(let minimum):
                check(minimum.minimum, 2...20, path: "\(path).minimum")
            case .spellBonus(let bonus):
                for (index, spell) in bonus.spells.enumerated() {
                    check(reference: spell, kind: .spell, path: "\(path).spells[\(index)]")
                }
                check(formula: bonus.damage, use: .roll, entry: entry, path: "\(path).damage")
            case .hitDamage(let damage):
                if damage.attacks.isEmpty { report("\(path).attacks", "pick at least one") }
                check(formula: damage.amount, use: .roll, entry: entry, path: "\(path).amount")
            case .unarmedStrike(let strike):
                check(formula: strike.damage, use: .roll, entry: entry, path: "\(path).damage")
            case .weaponAbility(let weapon):
                check(formula: weapon.damage, use: .roll, entry: entry, path: "\(path).damage")
            case .effect(let effect):
                check(id: effect.id, seen: &partIDs, path: path)
                check(name: effect.name, path: path)
                if effect.id == .situational {
                    report("\(path).id", "can't be '\(effect.id.string)'")
                }
                check(
                    grants: effect.grants,
                    entry: entry,
                    partIDs: &partIDs,
                    path: "\(path).grants",
                )
            case .spell(let spell):
                check(id: spell.id, seen: &partIDs, path: path)
                check(reference: spell.spell, kind: .spell, path: "\(path).spell")
                for (formula, field) in [
                    (spell.castingLevel, "castingLevel"),
                    (spell.dc, "dc"),
                    (spell.attackBonus, "attackBonus"),
                ] {
                    check(formula: formula, use: .number, entry: entry, path: "\(path).\(field)")
                }
                check(costs: spell.costs, entry: entry, path: path)
                check(slot: spell.spellSlot, path: path)
                if spell.spellSlot != nil, spell.castingLevel != nil {
                    report("\(path).castingLevel", "comes from the spell slot")
                }
                if spell.spellSlot?.maximumCounted != nil {
                    report("\(path).spellSlot.maximumCounted", "only works for actions")
                }
            case .abilityIncrease(let increase):
                check(id: increase.id, seen: &partIDs, path: path)
                check(increase.amount, 1...10, path: "\(path).amount")
            case .spellList(let list):
                for (index, spell) in list.spells.enumerated() {
                    check(reference: spell, kind: .spell, path: "\(path).spells[\(index)]")
                }
            case .modifier(let modifier):
                check(formula: modifier.amount, use: .number, entry: entry, path: "\(path).amount")
                for (index, id) in modifier.spellClasses.enumerated() {
                    check(reference: id, kind: .characterClass, path: "\(path).spellClasses[\(index)]")
                }
                if !modifier.spellClasses.isEmpty, !modifier.stat.isForSpells {
                    report("\(path).spellClasses", "only for spell attack rolls and save DCs")
                }
            case .resource(let resource):
                check(id: resource.id, seen: &partIDs, path: path)
                check(name: resource.name, path: path)
                check(
                    formula: resource.maximum,
                    use: .numberWithDC,
                    entry: entry,
                    path: "\(path).maximum",
                )
                for (index, recovery) in resource.recovery.enumerated() {
                    if let level = recovery.level {
                        check(level: level, path: "\(path).recovery[\(index)].level")
                    }
                    check(
                        formula: recovery.amount,
                        use: .rollWithDC,
                        entry: entry,
                        path: "\(path).recovery[\(index)].amount",
                    )
                }
            case .action(let action):
                check(id: action.id, seen: &partIDs, path: path)
                check(name: action.name, path: path)
                check(action: action, entry: entry, path: path)
            case .infusion(let infusion):
                if infusion.items.isEmpty { report("\(path).items", "must not be empty") }
                for (index, item) in infusion.items.enumerated() {
                    check(item: item, path: "\(path).items[\(index)]")
                }
            case .entry(let id):
                check(reference: id, kind: nil, path: "\(path).entry")
            case .prose(let text):
                if text.allSatisfy({ $0.isWhitespace }) { report("\(path).text", "must not be empty") }
            case .choice(let choice):
                check(id: choice.id, seen: &partIDs, path: path)
                check(name: choice.name, path: path)
                check(formula: choice.count, use: .number, entry: entry, path: "\(path).count")
                check(
                    source: choice.from,
                    choice: choice.id,
                    isOptional: choice.isOptional,
                    entry: entry,
                    partIDs: &partIDs,
                    path: "\(path).from",
                )
            }
        }
    }

    private mutating func check(action: Action, entry: Entry, path: String) {
        check(costs: action.costs, entry: entry, path: path)
        if
            let effect = action.effect,
            !hasEffect(effect, from: entry),
            !isAbsent(effect.entry)
        {
            report("\(path).effect", "no effect '\(effect.string)'")
        }
        if action.consumesItem, entry.details.item == nil {
            report("\(path).consumesItem", "only works for items")
        }
        let usesSomething = !action.costs.isEmpty || action.spellSlot != nil
            || !action.regains.isEmpty || action.regainsSlots != nil
        if usesSomething, entry.details.kind == .spell {
            report(path, "a spell's own actions can't spend or regain uses or spell slots")
        }
        if action.spellSlot != nil, action.costs.contains(where: { $0.maximumAmount != nil }) {
            report("\(path).costs", "can't vary in an action that spends a spell slot")
        }
        check(slot: action.spellSlot, path: path)
        for (index, gain) in action.regains.enumerated() {
            let path = "\(path).regains[\(index)]"
            check(resource: gain.resource, entry: entry, path: path)
            check(formula: gain.amount, use: .number, entry: entry, path: "\(path).amount")
            check(formula: gain.perExtra, use: .number, entry: entry, path: "\(path).perExtra")
        }
        check(
            formula: action.regainsSlots?.maximumLevel,
            use: .number,
            entry: entry,
            path: "\(path).regainsSlots.maximumLevel",
        )
        check(
            formula: action.regainsSlots?.totalLevels,
            use: .number,
            entry: entry,
            path: "\(path).regainsSlots.totalLevels",
        )
        check(
            formula: action.attack?.bonus,
            use: .number,
            entry: entry,
            path: "\(path).attack.bonus",
        )
        check(
            formula: action.attack?.count,
            use: .number,
            entry: entry,
            path: "\(path).attack.count",
        )
        check(formula: action.save?.dc, use: .numberWithDC, entry: entry, path: "\(path).save.dc")
        for (index, damage) in action.damage.enumerated() {
            let path = "\(path).damage[\(index)]"
            check(formula: damage.amount, use: .rollWithDC, entry: entry, path: "\(path).amount")
            check(
                formula: damage.perExtra,
                use: .rollWithDC,
                entry: entry,
                path: "\(path).perExtra",
            )
        }
        check(formula: action.roll, use: .rollWithDC, entry: entry, path: "\(path).roll")
        check(
            formula: action.healing?.amount,
            use: .rollWithDC,
            entry: entry,
            path: "\(path).healing.amount",
        )
        check(
            formula: action.healing?.perExtra,
            use: .rollWithDC,
            entry: entry,
            path: "\(path).healing.perExtra",
        )
    }

    private mutating func check(costs: [Action.Cost], entry: Entry, path: String) {
        for (index, cost) in costs.enumerated() {
            let path = "\(path).costs[\(index)]"
            check(
                formula: cost.maximumAmount,
                use: .numberWithDC,
                entry: entry,
                path: "\(path).maximumAmount",
            )
            check(formula: cost.amount, use: .numberWithDC, entry: entry, path: "\(path).amount")
            if costs[..<index].contains(where: { $0.resource == cost.resource }) {
                report("\(path).resource", "listed twice")
            }
            check(resource: cost.resource, entry: entry, path: path)
        }
    }

    private mutating func check(resource: PartReference, entry: Entry, path: String) {
        if !hasResource(resource, from: entry), !isAbsent(resource.entry) {
            report("\(path).resource", "no resource '\(resource.string)'")
        }
    }

    private mutating func check(
        source: ChoiceSource,
        choice: PartID,
        isOptional: Bool,
        entry: Entry,
        partIDs: inout Set<PartID>,
        path: String,
    ) {
        switch source {
        case .entries(let filter):
            check(
                formula: filter.minimumSpellLevel,
                use: .number,
                entry: entry,
                path: "\(path).minimumSpellLevel",
            )
            check(
                formula: filter.maximumSpellLevel,
                use: .number,
                entry: entry,
                path: "\(path).maximumSpellLevel",
            )
            check(costs: filter.castingCosts ?? [], entry: entry, path: "\(path).castingCosts")
            if filter.castingCosts != nil, filter.kind != .spell {
                report("\(path).castingCosts", "only works for spells")
            }
            check(
                formula: filter.castingLevel,
                use: .number,
                entry: entry,
                path: "\(path).castingLevel",
            )
            if filter.castingLevel != nil, filter.castingCosts == nil {
                report("\(path).castingLevel", "needs a way to cast it without a spell slot")
            }
            for (index, id) in filter.pickedFor.enumerated() {
                if id == choice {
                    report("\(path).pickedFor[\(index)]", "can't be the choice itself")
                } else if !hasChoice(id, in: entry) {
                    report("\(path).pickedFor[\(index)]", "no choice '\(id.string)'")
                }
            }
            if !isOptional, !hasEntry(where: { filter.matches($0) }) {
                report(path, "matches no entries")
            }
        case .spellcastingAbility(let abilities):
            if abilities.isEmpty { report("\(path).abilities", "must not be empty") }
        case .proficiencies(let proficiencies), .expertise(let proficiencies):
            if proficiencies.isEmpty { report("\(path).proficiencies", "must not be empty") }
        case .abilityScores(let scores):
            if scores.abilities.isEmpty { report("\(path).abilities", "must not be empty") }
            check(scores.maximumEach, 1...30, path: "\(path).maximumEach")
            check(scores.maximumScore, 1...30, path: "\(path).maximumScore")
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

    private mutating func check(slot: SlotCost?, path: String) {
        check(slot?.minimumLevel, 1...9, path: "\(path).spellSlot.minimumLevel")
        check(slot?.maximumCounted, 1...9, path: "\(path).spellSlot.maximumCounted")
    }

    private func hasChoice(_ id: PartID, in entry: Entry) -> Bool {
        entry.allGrants.contains {
            switch $0 {
            case .choice(let choice): choice.id == id
            default: false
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

    private mutating func check(_ number: Int?, _ range: ClosedRange<Int>, path: String) {
        if let number, !range.contains(number) {
            report(path, "must be \(range.lowerBound) to \(range.upperBound)")
        }
    }

    /// What a formula is for, which decides what it can contain.
    private enum FormulaUse {
        /// A number the sheet needs to know, so it can't have dice.
        case number
        case numberWithDC
        case roll
        case rollWithDC
        /// Read by other formulas, so it can only have dice, or levels.
        case scaling

        var allowsDice: Bool {
            switch self {
            case .roll, .rollWithDC, .scaling: true
            case .number, .numberWithDC: false
            }
        }

        var allowsSaveDC: Bool {
            switch self {
            case .numberWithDC, .rollWithDC: true
            case .number, .roll, .scaling: false
            }
        }
    }

    private mutating func check(
        formula: Formula?,
        use: FormulaUse,
        entry: Entry,
        path: String,
    ) {
        guard let formula else { return }
        for leaf in formula.leaves {
            switch leaf {
            case .constant, .variable(.prof), .variable(.level), .variable(.classLevel):
                break
            case .dice:
                if !use.allowsDice { report(path, "can't contain dice") }
            case .variable(.spellDC):
                if !use.allowsSaveDC { report(path, "can't use spellDC") }
            case .variable(.speed), .variable(.spellMod), .abilityModifier, .speed:
                if use == .scaling { report(path, "can't use abilities or speed") }
            case .variable(.attunedItems):
                if use == .scaling { report(path, "can't use attunedItems") }
            case .scaling(let reference):
                if use == .scaling {
                    report(path, "can't refer to another scaling value")
                } else if let scaling = scaling(reference, from: entry) {
                    if !use.allowsDice, hasDice(scaling) { report(path, "can't contain dice") }
                } else if !isAbsent(reference.entry) {
                    report(path, "no scaling value '\(reference.string)'")
                }
            case .sum, .negative, .product, .maximum, .half:
                break // Made of leaves.
            }
        }
        // Which of two rolls is larger isn't known until they're rolled.
        let hasDiceInFunction = formula.leavesInFunctions.contains { leaf in
            switch leaf {
            case .dice: true
            case .scaling(let reference): scaling(reference, from: entry).map { hasDice($0) } == true
            default: false
            }
        }
        if hasDiceInFunction { report(path, "max() and half() can't contain dice") }
    }

    private func scaling(_ reference: PartReference, from entry: Entry) -> Scaling? {
        let target = reference.entry.map { entries[$0] } ?? entry
        return target?.scaling.first { $0.id == reference.part }
    }

    private func hasDice(_ scaling: Scaling) -> Bool {
        scaling.values.values.contains { formula in
            formula.leaves.contains {
                switch $0 {
                case .dice: true
                default: false
                }
            }
        }
    }

    private mutating func check(reference: EntryID, kind: Details.Kind?, path: String) {
        guard let target = entries[reference] else {
            if isAbsent(reference) { return }
            report(path, "no entry '\(reference.string)'")
            return
        }
        if let kind, target.details.kind != kind {
            report(path, "'\(reference.string)' is not a \(kind.rawValue)")
        }
    }

    /// Links must lead to entries, so packs can't send anyone to a website.
    private mutating func check(links text: String, path: String) {
        for link in text.matches(of: #/\]\(([^()]*)\)/#) {
            let target = String(link.output.1)
            let id = try? EntryID(string: target)
            if id.flatMap({ entries[$0] }) == nil, !isAbsent(id) {
                report(path, "link to unknown entry '\(target)'")
            }
        }
    }

    // MARK: - Lookups

    /// Nil if it's a UUID.
    private static func book(id: EntryID) -> Substring? {
        let parts = id.string.split(separator: ":", maxSplits: 1)
        return parts.count == 2 ? parts[0] : nil
    }

    /// Whether an entry is in a book that the player doesn't have, or a pack
    /// that's turned off. The sheet says so if it matters.
    private func isAbsent(_ id: EntryID?) -> Bool {
        guard let id else { return false }
        if turnedOff[id] != nil { return true }
        guard let book = Self.book(id: id) else { return false }
        return !books.contains(book)
    }

    /// Counts those that are turned off.
    private func hasEntry(where isMatch: (Entry) -> Bool) -> Bool {
        entries.values.contains(where: isMatch) || turnedOff.values.contains(where: isMatch)
    }

    private func hasResource(_ reference: PartReference, from entry: Entry) -> Bool {
        let target = reference.entry.map { entries[$0] } ?? entry
        return target?.allGrants.contains {
            switch $0 {
            case .resource(let resource): resource.id == reference.part
            default: false
            }
        } ?? false
    }

    private func hasEffect(_ reference: PartReference, from entry: Entry) -> Bool {
        let target = reference.entry.map { entries[$0] } ?? entry
        return target?.allGrants.contains {
            switch $0 {
            case .effect(let effect): effect.id == reference.part
            default: false
            }
        } ?? false
    }

    /// Looks as far as `ActiveGrants` follows.
    private func grantsItself(_ id: EntryID) -> Bool {
        var visited: Set<EntryID> = []
        var current: Set<EntryID> = [id]
        for _ in 0..<ActiveGrants.maximumDepth where !current.isEmpty {
            let next = Set(current.flatMap { entries[$0]?.allGrants ?? [] }.compactMap {
                switch $0 {
                case .entry(let granted): granted
                default: nil
                }
            })
            if next.contains(id) { return true }
            current = next.subtracting(visited)
            visited.formUnion(next)
        }
        return false
    }
}
