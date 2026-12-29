import Foundation

/// An entry the character has, and how they got it.
struct ActiveEntry: Sendable {
    let entry: Entry
    /// The name of what granted it.
    let source: String
    /// The choice that picked it, or that led to what granted it.
    let choice: ChoiceKey?
    /// The class it came from, if any.
    let characterClass: EntryID?
    /// The level its grants and scaling go by.
    var level: Int
    /// Whether it's from a feat, which goes by the character's level even if a
    /// class let them pick it.
    var isFromFeat = false
    /// How many entries led to this one.
    var depth: Int
    /// Chosen for the spells it grants, if the player got to.
    var spellcastingAbility: Ability?
    /// The level that gave it, in its class if it has one.
    var gainedAt = 1

    /// For grants inside this entry's options and effects.
    var nested: ActiveEntry {
        var nested = self
        nested.depth += 1
        return nested
    }
}

struct ActiveGrant: Sendable {
    let grant: Grant
    let owner: ActiveEntry
    var conditions: [Condition] = []
    /// Whether it's up to the player to apply it.
    var isSituational = false
}

struct ActiveEffect: Sendable {
    let id: PartReference
    let name: String
    let outlastsRest: Bool
    let owner: ActiveEntry
    let isActive: Bool
    /// Whether it isn't the character's own.
    let isApplied: Bool
}

/// What choices depend on that isn't known until the grants are, so it comes
/// from following them once before.
struct Preliminaries: Equatable {
    var abilityModifiers: [Ability: Int]
    /// Tags that spells have for this character.
    var spellTags: [EntryID: [String]] = [:]
    /// Nil until they're known.
    var proficiencies: Set<Proficiency>?
    /// Features that others replace.
    var replaced: Set<EntryID> = []
}

/// Follows grants from the character's race, background, classes, and items
/// to find everything they have.
struct ActiveGrants {
    /// Stands for the character's own grants.
    static let ownID = EntryID(trusted: "character")
    /// How deeply entries, options, and effects can grant each other. The SRD
    /// needs about 5, and too many would overflow the stack.
    static let maximumDepth = 12

    private let character: PlayerCharacter
    private let content: Content
    private let preliminaries: Preliminaries
    private var visited: Set<String> = []

    private(set) var entries: [ActiveEntry] = []
    /// Grants the character's level allows, except entries and choices, which
    /// are followed instead.
    private(set) var grants: [ActiveGrant] = []
    private(set) var effects: [ActiveEffect] = []
    private(set) var choices: [Sheet.Choice] = []
    /// Spells the character can cast as Rituals without preparing them.
    private(set) var ritualSpells: [(spell: EntryID, owner: ActiveEntry)] = []
    /// Spells that come without being picked. `isKnown` is for those cast like
    /// other spells, rather than in their own way.
    private(set) var givenSpells: [(spell: EntryID, owner: ActiveEntry, isKnown: Bool)] = []
    private(set) var spellTags: [EntryID: [String]] = [:]
    /// Entries that set the spellcasting ability for the spells they grant.
    private(set) var spellcasters: [ActiveEntry] = []
    /// Increases of 1.
    private(set) var abilityIncreases: [(ability: Ability, label: String, maximum: Int)] = []
    /// Values that options can have, and each source that gives them.
    private var sources: [String: [String]] = [:]
    private var choiceSources: [ChoiceKey: ChoiceSource] = [:]
    /// Picks that the character has from something else too.
    private(set) var repeatedPicks: [String] = []
    /// For races that come in several.
    private(set) var size: Race.Size?
    private(set) var warnings: [String] = []
    /// Content the character uses that isn't installed, each once.
    private(set) var missing: [EntryID] = []
    private var pickWarnings: [String] = []

    init(character: PlayerCharacter, content: Content, preliminaries: Preliminaries) {
        self.character = character
        self.content = content
        self.preliminaries = preliminaries
        for id in [character.race, character.background].compactMap({ $0 }) {
            follow(id: id, source: character.name)
        }
        resolveSize()
        // A feature that several classes give goes by the highest level.
        for characterClass in character.classes.sorted(by: { $0.level > $1.level }) {
            follow(
                id: characterClass.id,
                source: character.name,
                characterClass: characterClass.id,
            )
        }
        for item in character.inventory {
            for id in [item.item, item.base, item.infusion?.feature].compactMap({ $0 })
                where content.entries[id] == nil
            {
                addMissing(id: id)
            }
            guard let id = item.item, let entry = content.entries[id], !item.isElsewhere else {
                continue
            }
            let characterClass = infuser(item: item)
            let isActive = entry.details.item?.requiresAttunement != true || item.isAttuned
            if item.isEquipped, isActive {
                follow(id: id, source: "Inventory", characterClass: characterClass)
            } else if isActive {
                applyConsumable(entry: entry, characterClass: characterClass)
            }
        }
        let own = ActiveEntry(
            entry: Entry(id: Self.ownID, name: "Your adjustments", grants: character.grants),
            source: character.name,
            choice: nil,
            characterClass: nil,
            level: character.level,
            depth: 0,
        )
        entries.append(own)
        apply(grants: character.grants, owner: own)
        for id in character.appliedEffects ?? [] { apply(effect: id) }
        applyLeftoverEffects()

        for id in character.activeEffects + (character.appliedEffects ?? []) {
            if let entry = id.entry, self.entry(entry) == nil { addMissing(id: entry) }
        }

        markRepeats()

        let moved = choices.filter { $0.increase != nil }.flatMap { $0.answer }
        if Set(moved).count < moved.count {
            warnings.append("Each of your race's increases has to go to a different ability")
        }
        if missing.isEmpty {
            warnings += pickWarnings
        } else {
            // Picks may only seem not to fit because of what's missing.
            warnings.insert(missingWarning, at: 0)
        }
    }

    /// Says which options the character has from somewhere else.
    private mutating func markRepeats() {
        var expertise: [String: [String]] = [:]
        for active in grants {
            let grant = active.grant
            let owner = active.owner
            switch grant {
            case .proficiency(let proficiency):
                sources[proficiency.string, default: []].append(owner.entry.name)
            case .expertise(let proficiency):
                expertise[proficiency.string, default: []].append(owner.entry.name)
            default: break
            }
        }
        var noted: Set<String> = []
        for index in choices.indices {
            let choice = choices[index]
            let known: [String: [String]]
            switch choiceSources[choice.id] {
            case .proficiencies: known = sources
            case .expertise: known = expertise
            // A spellbook lists spells that other choices prepare.
            case .entries(let filter): known = filter.isRitualOnly ? [:] : sources
            case .abilityScores, .spellcastingAbility, .options, nil: known = [:]
            }
            for (position, option) in choice.options.enumerated() {
                var others = known[option.value] ?? []
                let isPicked = choice.answer.contains(option.value)
                if isPicked, let own = others.firstIndex(of: choice.source.name) {
                    others.remove(at: own)
                }
                guard let other = others.first else { continue }
                choices[index].options[position].alsoFrom = other
                guard isPicked, noted.insert(option.value).inserted else { continue }
                repeatedPicks.append(choice.source.name == other
                    ? "\(other): you have \(option.name) twice"
                    : "You have \(option.name) from both \(choice.source.name) and \(other)")
            }
        }
    }

    /// Features that the character's others replace. Something that's replaced
    /// doesn't replace anything itself.
    var replaced: Set<EntryID> {
        var replaced: Set<EntryID> = []
        for entry in entries.map({ $0.entry }) where !entry.replaces.isEmpty {
            guard !replaced.contains(entry.id) else { continue }
            let targets = Set(entry.replaces)
            replaced.formUnion(targets)
            for copy in content.entries.values where !targets.isDisjoint(with: copy.copiedFrom) {
                // It can be a copy of what it replaces.
                if targets.isDisjoint(with: copy.replaces) { replaced.insert(copy.id) }
            }
        }
        return replaced
    }

    /// Effects can outlast what gave them, such as a potion, and the player
    /// needs to see them to turn them off.
    private mutating func applyLeftoverEffects() {
        // Outer effects first, since those lead to the ones inside, and to
        // entries that have toggles.
        let leftovers = character.activeEffects.filter { !hasEffect($0) }
            .compactMap { id -> (id: PartReference, entry: Entry, found: Entry.FoundEffect?)? in
                guard
                    let entryID = id.entry,
                    !preliminaries.replaced.contains(entryID),
                    let entry = entry(entryID)
                else { return nil }
                return (id, entry, entry.effect(id.part))
            }.sorted { ($0.found?.enclosing.count ?? .max) < ($1.found?.enclosing.count ?? .max) }
        for (id, entry, found) in leftovers where !hasEffect(id) {
            // The character had the level that gives it.
            if let found {
                // Ending an effect ends the ones inside it.
                let isEnclosed = found.enclosing.allSatisfy {
                    isOn(PartReference(entry: entry.id, part: $0))
                }
                guard isEnclosed, !found.effect.isForOthers else { continue }
                let owner = owner(leftover: entry, minimumLevel: found.level)
                add(found.effect, owner: owner, isActive: true)
            } else if id.part == .situational {
                let toggled = entry.grants.filter { $0.isToggled }
                let minimumLevel = toggled.map { $0.level ?? 1 }.min() ?? 1
                let owner = owner(leftover: entry, minimumLevel: minimumLevel)
                apply(grants: toggled.filter { $0.level ?? 1 <= owner.level }.map {
                    var grant = $0
                    grant.level = nil
                    return grant
                }, owner: owner)
            }
        }
    }

    private func entry(_ id: EntryID) -> Entry? {
        id == Self.ownID ? entries.first { $0.entry.id == id }?.entry : content.entries[id]
    }

    private func isOn(_ effect: PartReference) -> Bool {
        character.activeEffects.contains(effect)
            || character.appliedEffects?.contains(effect) == true
    }

    /// The character might still have the entry, but not the part of it that
    /// gives the effect.
    private func owner(leftover entry: Entry, minimumLevel: Int) -> ActiveEntry {
        if var owner = entries.first(where: { $0.entry.id == entry.id }) {
            owner.level = max(owner.level, minimumLevel)
            return owner
        }
        // What else it was from is gone, so amounts that depend on a class are
        // approximate.
        let characterClass = character.inventory.first { $0.item == entry.id }
            .flatMap { infuser(item: $0) }
        let classLevel = character.classes.first { $0.id == characterClass }?.level
        return ActiveEntry(
            entry: entry,
            source: entry.name,
            choice: nil,
            characterClass: characterClass,
            level: max(classLevel ?? character.level, minimumLevel),
            depth: 0,
        )
    }

    /// An infused item goes by the level and spells of the class that infused
    /// it.
    private func infuser(item: PlayerCharacter.InventoryItem) -> EntryID? {
        item.infusion.flatMap { infusion in
            entries.first { $0.entry.id == infusion.feature }?.characterClass
        }
    }

    /// Something that others put on the character.
    private mutating func apply(effect id: PartReference) {
        guard let (effect, entry) = content.effect(id), !hasEffect(id) else { return }
        let owner = ActiveEntry(
            entry: entry,
            source: entry.name,
            choice: nil,
            characterClass: nil,
            level: character.level,
            depth: 0,
        )
        add(effect, owner: owner, isActive: true, isApplied: true)
    }

    private mutating func add(
        _ effect: Effect,
        owner: ActiveEntry,
        isActive: Bool,
        isApplied: Bool = false,
    ) {
        effects.append(ActiveEffect(
            id: PartReference(entry: owner.entry.id, part: effect.id),
            name: effect.name,
            outlastsRest: effect.outlastsRest,
            owner: owner,
            isActive: isActive,
            isApplied: isApplied,
        ))
        if isActive { apply(grants: effect.grants, owner: owner.nested) }
    }

    /// What a reference means for this character: if they have a copy of its
    /// entry instead, the same part of the copy.
    func resolve(_ reference: PartReference) -> PartReference {
        guard let id = reference.entry, !entries.contains(where: { $0.entry.id == id }) else {
            return reference
        }
        let copies = entries.map { $0.entry }.filter {
            $0.copiedFrom.contains(id) && $0.hasPart(reference.part)
        }
        guard let copy = copies.first else { return reference }
        return PartReference(entry: copy.id, part: reference.part)
    }

    private func hasEffect(_ id: PartReference) -> Bool {
        effects.contains { $0.id == id }
    }

    private mutating func addMissing(id: EntryID) {
        if !missing.contains(id) { missing.append(id) }
    }

    private var missingWarning: String {
        let names = missing.compactMap { id in
            if let entry = content.turnedOff[id] { return "\(entry.name) (turned off)" }
            return id.pack.map { "\(id.nameFromID) (\($0.uppercased()))" }
        }
        let homebrew = missing.count - names.count
        // An infusion and what it makes can have the same name.
        var seen: Set<String> = []
        let distinct = names.filter { seen.insert($0).inserted }
        let others = homebrew == 0 ? [] : ["\(homebrew) homebrew \(homebrew == 1 ? "entry" : "entries")"]
        return "This character uses content that isn't here: "
            + (distinct + others).joined(separator: ", ")
            + ". Some numbers and options will be off until it's back. Your picks are kept."
    }

    /// Items to drink, read, or throw work without being equipped.
    private mutating func applyConsumable(entry: Entry, characterClass: EntryID?) {
        guard !visited.contains(entry.id.string) else { return }
        let owner = ActiveEntry(
            entry: entry,
            source: "Inventory",
            choice: nil,
            characterClass: characterClass,
            level: character.classes.first { $0.id == characterClass }?.level ?? character.level,
            depth: 0,
        )
        for leveled in entry.grants {
            switch leveled.grant {
            case .action(let action) where action.consumesItem:
                grants.append(ActiveGrant(grant: leveled.grant, owner: owner))
            case .prose:
                grants.append(ActiveGrant(grant: leveled.grant, owner: owner))
            case .effect: apply(grants: [leveled], owner: owner)
            default: break
            }
        }
    }

    private mutating func follow(
        id: EntryID,
        source: String,
        choice: ChoiceKey? = nil,
        characterClass: EntryID? = nil,
        depth: Int = 0,
        spellcastingAbility: Ability? = nil,
        gainedAt: Int = 1,
        isFromFeat: Bool = false,
    ) {
        guard !preliminaries.replaced.contains(id) else { return }
        guard let entry = content.entries[id] else {
            addMissing(id: id)
            return
        }
        // Having something twice does nothing, except for some feats.
        var occurrence = id.string
        var classLevel = character.classes.first { $0.id == characterClass }?.level
        var isFromFeat = isFromFeat
        switch entry.details {
        case .feat(let feat):
            isFromFeat = true
            if feat.isRepeatable, let choice { occurrence = "\(choice.string)>\(id.string)" }
        case .spell:
            // Cantrips go by the character's level.
            classLevel = nil
        default:
            break
        }
        if occurrence == id.string { sources[id.string, default: []].append(source) }
        guard visited.insert(occurrence).inserted else {
            return
        }
        let active = ActiveEntry(
            entry: entry,
            source: source,
            choice: choice,
            characterClass: characterClass,
            level: isFromFeat ? character.level : classLevel ?? character.level,
            isFromFeat: isFromFeat,
            depth: depth,
            spellcastingAbility: spellcastingAbility,
            gainedAt: gainedAt,
        )
        entries.append(active)
        apply(grants: entry.grants, owner: active)
    }

    private mutating func apply(grants leveled: [LeveledGrant], owner: ActiveEntry) {
        let available = leveled.filter { isAvailable($0, owner: owner) }
        guard !available.isEmpty else { return }
        guard owner.depth < Self.maximumDepth else {
            warnings.append("\(owner.entry.name) is granted by too long a chain of entries")
            return
        }
        var owner = owner
        for item in available {
            // Affects the other grants, so it goes first.
            guard
                case .choice(let choice) = item.grant,
                case .spellcastingAbility(let abilities) = choice.from
            else { continue }
            if abilities.count == 1 {
                owner.spellcastingAbility = abilities[0]
            } else {
                let answer = resolve(choice: choice, owner: owner).first
                owner.spellcastingAbility = answer.flatMap { Ability(rawValue: $0) }
            }
            if owner.spellcastingAbility != nil { spellcasters.append(owner) }
        }
        for item in available {
            var owner = owner
            // That's a level in its class.
            if !item.usesCharacterLevel { owner.gainedAt = max(owner.gainedAt, item.level ?? 1) }
            switch item.grant {
            case .modifier, .proficiency, .expertise, .resistance, .immunity, .conditionImmunity,
                 .rollMode, .rollBonus, .rollMinimum, .hitDamage, .spellBonus, .unarmedStrike,
                 .weaponAbility, .resource, .action, .prose:
                add(item, owner: owner)
            case .effect(let effect):
                let id = PartReference(entry: owner.entry.id, part: effect.id)
                guard !effect.isForOthers, !hasEffect(id) else { continue }
                // Others can have put on one that the character has too.
                add(effect, owner: owner, isActive: isOn(id))
            case .spell(let spell):
                add(item, owner: owner)
                givenSpells.append((spell.spell, owner, false))
                applyEffects(spell: spell.spell, owner: owner, isPrepared: true)
            case .infusion(let infusion):
                add(item, owner: owner)
                if !isInstalled(infusion), let id = infusion.items.first { addMissing(id: id) }
            case .entry(let id):
                givenSpells.append((id, owner, true))
                follow(
                    id: id,
                    source: owner.entry.name,
                    choice: owner.choice,
                    characterClass: owner.characterClass,
                    depth: owner.depth + 1,
                    spellcastingAbility: owner.spellcastingAbility,
                    gainedAt: owner.gainedAt,
                    isFromFeat: owner.isFromFeat,
                )
            case .spellList(let list):
                for spell in list.spells { spellTags[spell, default: []].append(list.tag) }
            case .abilityIncrease(let increase):
                resolve(increase: increase, owner: owner)
            case .choice(let choice):
                switch choice.from {
                case .spellcastingAbility: break
                default: resolve(choice: choice, owner: owner)
                }
            }
        }
    }

    private mutating func add(_ leveled: LeveledGrant, owner: ActiveEntry) {
        var isSituational = leveled.isSituational
        switch leveled.grant.situationalUse {
        case .toggled where leveled.isToggled:
            guard isOn(owner: owner) else { return }
            isSituational = false
        case .toggled, .shown, nil: break
        }
        grants.append(ActiveGrant(
            grant: leveled.grant,
            owner: owner,
            conditions: leveled.conditions,
            isSituational: isSituational,
        ))
    }

    /// Whether the player turned on the entry's situational grants, which share
    /// an effect.
    private mutating func isOn(owner: ActiveEntry) -> Bool {
        let id = PartReference(entry: owner.entry.id, part: .situational)
        let isActive = character.activeEffects.contains(id)
        if !hasEffect(id) {
            effects.append(ActiveEffect(
                id: id,
                name: owner.entry.name,
                outlastsRest: true,
                owner: owner,
                isActive: isActive,
                isApplied: false,
            ))
        }
        return isActive
    }

    private func isInstalled(_ infusion: Infusion) -> Bool {
        infusion.items.contains { content.entries[$0] != nil }
    }

    /// False for an entry that only makes items that aren't installed.
    private func isUsable(_ entry: Entry) -> Bool {
        let infusions = entry.grants.compactMap { leveled -> Infusion? in
            guard case .infusion(let infusion) = leveled.grant else { return nil }
            return infusion
        }
        return infusions.isEmpty || infusions.contains { isInstalled($0) }
    }

    private func isAvailable(_ grant: LeveledGrant, owner: ActiveEntry) -> Bool {
        let level = grant.usesCharacterLevel ? character.level : owner.level
        guard (grant.level ?? 0) <= level else { return false }
        let isFirstClass = character.classes.first?.id == owner.characterClass
        return switch grant.classUse {
        case nil: true
        case .first: isFirstClass
        case .additional: !isFirstClass
        }
    }

    /// If the spell isn't prepared, only the effects that are on, or that the
    /// player has to pick from after casting it.
    private mutating func applyEffects(spell: EntryID, owner: ActiveEntry, isPrepared: Bool) {
        guard let entry = content.entries[spell], !visited.contains(spell.string) else { return }
        let named = Set(entry.grants.compactMap { leveled -> PartReference? in
            guard case .action(let action) = leveled.grant else { return nil }
            return action.effect
        })
        let effects = entry.grants.filter {
            switch $0.grant {
            case .effect(let effect):
                isPrepared || named.count > 1 || character.activeEffects.contains(
                    PartReference(entry: spell, part: effect.id),
                )
            case .prose: true
            default: false
            }
        }
        apply(grants: effects, owner: ActiveEntry(
            entry: entry,
            source: owner.entry.name,
            choice: nil,
            characterClass: owner.characterClass,
            level: character.level,
            depth: owner.depth + 1,
            spellcastingAbility: owner.spellcastingAbility,
        ))
    }

    // MARK: - Choices

    private mutating func resolveSize() {
        guard
            let entry = entries.first(where: { $0.entry.id == character.race })?.entry,
            case .race(let race) = entry.details,
            race.sizes.count > 1
        else { return }
        let key = ChoiceKey(parent: nil, entry: entry.id, choice: PartID(trusted: "size"))
        size = character.answers[key]?.first.flatMap { Race.Size(rawValue: $0) }
            .flatMap { race.sizes.contains($0) ? $0 : nil }
        choices.append(Sheet.Choice(
            id: key,
            name: "Size",
            source: Sheet.Reference(id: entry.id, name: entry.name),
            characterClass: nil,
            level: 1,
            count: 1,
            maximumEach: 1,
            isOptional: false,
            answer: size.map { [$0.rawValue] } ?? [],
            unusedPicks: [],
            options: race.sizes.map {
                Sheet.Choice.Option(value: $0.rawValue, name: $0.rawValue.capitalized)
            },
            affectsAbilityScores: false,
            increase: nil,
        ))
    }

    private mutating func resolve(increase: AbilityIncrease, owner: ActiveEntry) {
        let key = ChoiceKey(parent: owner.choice, entry: owner.entry.id, choice: increase.id)
        let chosen = character.answers[key]?.first.flatMap { Ability(rawValue: $0) }
        let ability = chosen ?? increase.ability
        choices.append(Sheet.Choice(
            id: key,
            name: "+\(increase.amount)",
            source: Sheet.Reference(id: owner.entry.id, name: owner.entry.name),
            characterClass: owner.characterClass,
            level: owner.gainedAt,
            count: 1,
            maximumEach: 1,
            isOptional: false,
            answer: ability.map { [$0.rawValue] } ?? [],
            unusedPicks: [],
            options: Ability.allCases.map {
                Sheet.Choice.Option(value: $0.rawValue, name: $0.name)
            },
            affectsAbilityScores: true,
            increase: Sheet.Choice.Increase(amount: increase.amount, usual: increase.ability),
        ))
        guard let ability else { return }
        for _ in 0..<max(0, increase.amount) {
            abilityIncreases.append((ability, owner.entry.name, 20))
        }
    }

    /// Returns the valid answers.
    @discardableResult
    private mutating func resolve(choice: Choice, owner: ActiveEntry) -> [String] {
        let key = ChoiceKey(parent: owner.choice, entry: owner.entry.id, choice: choice.id)
        let count = max(0, choice.count.evaluate(context: context(owner: owner)).bonus)
        let maximumEach: Int
        switch choice.from {
        case .abilityScores(let scores): maximumEach = scores.maximumEach
        case .entries, .proficiencies, .expertise, .spellcastingAbility, .options:
            maximumEach = 1
        }
        choiceSources[key] = choice.from
        let tags: [String] = switch choice.from {
        case .entries(let filter): filter.tags
        default: []
        }
        let saved = character.answers[key] ?? []
        let missingPicks = missingPicks(saved: saved, source: choice.from)
        for id in missingPicks { addMissing(id: id) }
        let options = options(source: choice.from, owner: owner, saved: saved) + missingPicks.map {
            Sheet.Choice.Option(value: $0.string, name: "\(content.name(id: $0)) (missing)")
        }
        if choice.isOptional, options.isEmpty { return [] }
        let names = Dictionary(
            options.map { ($0.value, $0.name) },
            uniquingKeysWith: { first, _ in first },
        )

        // Answers that no longer fit are kept in the file, but not used.
        var answer: [String] = []
        var unused: [String] = []
        var problems: [String] = []
        for value in saved {
            if names[value] == nil {
                let proficiency = (try? Proficiency(string: value))?.name
                let name = (try? EntryID(string: value)).flatMap { content.entries[$0]?.name }
                    ?? proficiency ?? value
                switch choice.from {
                case .expertise(let all) where all.contains { $0.string == value }:
                    problems.append("Expertise in \(name) needs proficiency in it")
                default:
                    problems.append("\(name) isn't an option for \(choice.name)")
                }
            } else if answer.count(where: { $0 == value }) >= maximumEach {
                problems.append("\(names[value] ?? value) is picked too often for \(choice.name)")
            } else if answer.count == count {
                problems.append("\(choice.name) has more than \(count) \(count == 1 ? "pick" : "picks")")
            } else {
                answer.append(value)
                continue
            }
            unused.append(value)
        }
        if let problem = problems.first {
            pickWarnings.append("\(owner.entry.name): " + (problems.count == 1
                    ? problem
                    : "some picks for \(choice.name) no longer fit"))
        }

        choices.append(Sheet.Choice(
            id: key,
            name: choice.name,
            source: Sheet.Reference(id: owner.entry.id, name: owner.entry.name),
            characterClass: owner.characterClass,
            level: owner.gainedAt,
            count: count,
            maximumEach: maximumEach,
            isOptional: choice.isOptional,
            answer: answer,
            unusedPicks: unused,
            options: options,
            affectsAbilityScores: choice.from.affectsAbilityScores,
            increase: nil,
            tags: tags,
        ))
        let missingValues = Set(missingPicks.map { $0.string })
        apply(
            answer: answer.filter { !missingValues.contains($0) },
            choice: choice,
            key: key,
            owner: owner,
        )
        return answer
    }

    private func missingPicks(saved: [String], source: ChoiceSource) -> [EntryID] {
        switch source {
        case .entries:
            saved.compactMap { try? EntryID(string: $0) }.filter { content.entries[$0] == nil }
        case .proficiencies, .expertise, .abilityScores, .spellcastingAbility, .options: []
        }
    }

    private mutating func apply(
        answer: [String],
        choice: Choice,
        key: ChoiceKey,
        owner: ActiveEntry,
    ) {
        for value in answer {
            switch choice.from {
            case .entries(let filter):
                guard let id = try? EntryID(string: value) else { continue }
                if filter.isRitualOnly {
                    ritualSpells.append((id, owner))
                    applyEffects(spell: id, owner: owner, isPrepared: false)
                    continue
                }
                if let costs = filter.castingCosts {
                    var spell = SpellGrant(id: choice.id, spell: id, costs: costs)
                    spell.castingLevel = filter.castingLevel
                    grants.append(ActiveGrant(grant: .spell(spell), owner: owner))
                }
                follow(
                    id: id,
                    source: owner.entry.name,
                    choice: key,
                    characterClass: owner.characterClass,
                    depth: owner.depth + 1,
                    spellcastingAbility: owner.spellcastingAbility,
                    gainedAt: owner.gainedAt,
                    isFromFeat: owner.isFromFeat,
                )
            case .spellcastingAbility:
                break // Applied by the caller.
            case .expertise:
                guard let proficiency = try? Proficiency(string: value) else { continue }
                grants.append(ActiveGrant(grant: .expertise(proficiency), owner: owner))
            case .proficiencies:
                guard let proficiency = try? Proficiency(string: value) else { continue }
                grants.append(ActiveGrant(grant: .proficiency(proficiency), owner: owner))
            case .abilityScores(let scores):
                guard let ability = Ability(rawValue: value) else { continue }
                abilityIncreases.append((ability, owner.entry.name, scores.maximumScore))
            case .options(let options):
                guard let option = options.first(where: { $0.id.string == value }) else { continue }
                apply(grants: option.grants, owner: owner.nested)
            }
        }
    }

    private func options(
        source: ChoiceSource,
        owner: ActiveEntry,
        saved: [String],
    ) -> [Sheet.Choice.Option] {
        switch source {
        case .entries(let filter):
            let context = context(owner: owner)
            let minimum = filter.minimumSpellLevel?.evaluate(context: context).bonus ?? 0
            let maximum = filter.maximumSpellLevel?.evaluate(context: context).bonus ?? 9
            let picked = Set(filter.pickedFor.flatMap { choice in
                let key = ChoiceKey(parent: owner.choice, entry: owner.entry.id, choice: choice)
                return choices.first { $0.id == key }?.answer ?? character.answers[key] ?? []
            })
            return options((content.entriesByKind[filter.kind] ?? []).filter { entry in
                guard
                    filter.matches(
                        entry,
                        extraTags: preliminaries.spellTags[entry.id] ?? [],
                    ),
                    entry.minimumLevel ?? 0 <= owner.level,
                    isUsable(entry) || saved.contains(entry.id.string)
                else { return false }
                if !filter.pickedFor.isEmpty, !picked.contains(entry.id.string) { return false }
                return switch entry.details {
                case .spell(let spell): spell.level >= minimum && spell.level <= maximum
                case .subclass(let subclass): subclass.characterClass == owner.characterClass
                case .subrace(let subrace): subrace.race == owner.entry.id
                default: true
                }
            })
        case .spellcastingAbility(let abilities):
            return abilities.map { Sheet.Choice.Option(value: $0.rawValue, name: $0.name) }
        case .expertise(let proficiencies):
            return proficiencies
                .filter { preliminaries.proficiencies?.contains($0) ?? true }
                .map { Sheet.Choice.Option(value: $0.string, name: $0.name) }
        case .proficiencies(let proficiencies):
            return proficiencies.map { Sheet.Choice.Option(value: $0.string, name: $0.name) }
        case .abilityScores(let scores):
            return scores.abilities.map {
                Sheet.Choice.Option(value: $0.rawValue, name: $0.name)
            }
        case .options(let options):
            return options.map {
                Sheet.Choice.Option(
                    value: $0.id.string,
                    name: $0.name,
                    text: owner.entry.text(option: $0.name),
                )
            }
        }
    }

    private func options(_ entries: [Entry]) -> [Sheet.Choice.Option] {
        entries.sorted { ($0.name, $0.id.string) < ($1.name, $1.id.string) }
            .map { Sheet.Choice.Option(value: $0.id.string, name: $0.name) }
    }

    /// For what has to be known before the rest of the sheet.
    func context(owner: ActiveEntry) -> FormulaContext {
        FormulaContext(
            abilityModifiers: preliminaries.abilityModifiers,
            proficiencyBonus: proficiencyBonus(level: character.level),
            level: character.level,
            classLevel: owner.level,
            spellModifier: 0,
            spellSaveDC: 0,
            speeds: [:],
            attunedItems: character.attunedItems,
            scaling: { [self] reference in
                scalingValue(
                    reference: resolve(reference),
                    owner: owner,
                    character: character,
                    content: content,
                )
            },
        )
    }
}

func abilityModifier(score: Int) -> Int {
    Int((Double(score - 10) / 2).rounded(.down))
}

func proficiencyBonus(level: Int) -> Int {
    2 + (max(1, level) - 1) / 4
}

/// The value at the owner's level, or for a class's scaling, at the
/// character's level in that class. `isLowest` is for one from something the
/// character doesn't have.
func scalingValue(
    reference: PartReference,
    owner: ActiveEntry,
    character: PlayerCharacter,
    content: Content,
    isLowest: Bool = false,
) -> Amount {
    var entry = owner.entry
    var level = owner.level
    if let id = reference.entry, id != entry.id {
        guard let other = content.entries[id] else { return Amount() }
        entry = other
        level = character.classes.first { $0.id == id }?.level ?? owner.level
    }
    let scaling = entry.scaling.first { $0.id == reference.part }
    if scaling?.usesCharacterLevel == true { level = character.level }
    if isLowest { level = 1 }
    return scaling?.value(level: level, characterLevel: character.level) ?? Amount()
}

// MARK: -

extension Scaling {
    /// Zero before the first level that has a value.
    func value(level: Int, characterLevel: Int) -> Amount {
        guard
            let start = values.keys.filter({ $0 <= level }).max(),
            let value = values[start]
        else { return Amount() }
        // Scaling values can't refer to others, so the names are all numbers.
        return value.evaluate(context: FormulaContext(
            abilityModifiers: [:],
            proficiencyBonus: proficiencyBonus(level: characterLevel),
            level: characterLevel,
            classLevel: level,
            spellModifier: 0,
            spellSaveDC: 0,
            speeds: [:],
            attunedItems: 0,
            scaling: { _ in Amount() },
        ))
    }
}
