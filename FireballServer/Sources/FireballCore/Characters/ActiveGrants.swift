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
    let level: Int
    /// How many entries led to this one.
    let depth: Int
}

/// Follows grants from the character's species, background, classes, and items
/// to find everything they have.
struct ActiveGrants {
    /// Stands for the character's own grants.
    static let ownID = EntryID(trusted: "character")
    /// How long a chain of entries that grant each other can be.
    static let maximumDepth = 30

    private let character: PlayerCharacter
    private let content: Content
    private var visited: Set<String> = []

    private(set) var entries: [ActiveEntry] = []
    /// Grants the character's level allows, except entries and choices, which
    /// are followed instead.
    private(set) var grants: [(grant: Grant, owner: ActiveEntry)] = []
    private(set) var choices: [Sheet.Choice] = []
    /// Weapons whose mastery the character can use.
    private(set) var masteredWeapons: Set<EntryID> = []
    /// Increases of 1.
    private(set) var abilityIncreases: [(ability: Ability, label: String, maximum: Int)] = []
    private(set) var warnings: [String] = []

    init(character: PlayerCharacter, content: Content) {
        self.character = character
        self.content = content
        for id in [character.species, character.background].compactMap({ $0 }) {
            follow(id: id, source: character.name, choice: nil, characterClass: nil, depth: 0)
        }
        // A feature that several classes give goes by the highest level.
        for characterClass in character.classes.sorted(by: { $0.level > $1.level }) {
            follow(
                id: characterClass.id,
                source: character.name,
                choice: nil,
                characterClass: characterClass.id,
                depth: 0,
            )
        }
        for item in character.inventory where item.isEquipped {
            guard let entry = content.entries[item.item] else {
                continue // Reported with the inventory.
            }
            if entry.details.item?.requiresAttunement == true, !item.isAttuned { continue }
            follow(id: item.item, source: "Inventory", choice: nil, characterClass: nil, depth: 0)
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
    }

    private mutating func follow(
        id: EntryID,
        source: String,
        choice: ChoiceKey?,
        characterClass: EntryID?,
        depth: Int,
    ) {
        guard let entry = content.entries[id] else {
            warnings.append("\(source) refers to missing content: \(id.string)")
            return
        }
        // Having something twice does nothing, except for some feats.
        var occurrence = id.string
        var isFeat = false
        var classLevel = character.classes.first { $0.id == characterClass }?.level
        switch entry.details {
        case .feat(let feat):
            isFeat = true
            if feat.isRepeatable, let choice { occurrence = "\(choice.string)>\(id.string)" }
        case .spell:
            // Cantrips go by the character's level.
            classLevel = nil
        default:
            break
        }
        guard visited.insert(occurrence).inserted else {
            if isFeat { warnings.append("\(source): you already have \(entry.name)") }
            return
        }
        guard depth < Self.maximumDepth else {
            warnings.append("\(entry.name) is granted by too long a chain of entries")
            return
        }
        let active = ActiveEntry(
            entry: entry,
            source: source,
            choice: choice,
            characterClass: characterClass,
            level: classLevel ?? character.level,
            depth: depth,
        )
        entries.append(active)
        apply(grants: entry.grants, owner: active)
    }

    private mutating func apply(grants leveled: [LeveledGrant], owner: ActiveEntry) {
        for item in leveled where (item.level ?? 0) <= owner.level {
            switch item.grant {
            case .modifier, .proficiency, .expertise, .resistance, .resource, .action:
                grants.append((item.grant, owner))
            case .entry(let id):
                follow(
                    id: id,
                    source: owner.entry.name,
                    choice: owner.choice,
                    characterClass: owner.characterClass,
                    depth: owner.depth + 1,
                )
            case .choice(let choice):
                resolve(choice: choice, owner: owner)
            }
        }
    }

    // MARK: - Choices

    private mutating func resolve(choice: Choice, owner: ActiveEntry) {
        let key = ChoiceKey(parent: owner.choice, entry: owner.entry.id, choice: choice.id)
        let count = max(0, choice.count.evaluate(context: context(owner: owner)).bonus)
        let maximumEach: Int
        switch choice.from {
        case .abilityScores(let scores): maximumEach = scores.maximumEach
        case .entries, .proficiencies, .weaponMasteries, .options: maximumEach = 1
        }
        let options = options(source: choice.from)
        let names = Dictionary(
            options.map { ($0.value, $0.name) },
            uniquingKeysWith: { first, _ in first },
        )

        // Answers that no longer fit are kept in the file, but not used.
        var answer: [String] = []
        for value in character.answers[key] ?? [] {
            if names[value] == nil {
                let name = (try? EntryID(string: value)).flatMap { content.entries[$0]?.name }
                warnings.append(
                    "\(owner.entry.name): \(name ?? value) isn't an option for \(choice.name)",
                )
            } else if answer.count(where: { $0 == value }) >= maximumEach {
                warnings.append(
                    "\(owner.entry.name): \(names[value] ?? value) is picked too often"
                        + " for \(choice.name)",
                )
            } else if answer.count == count {
                warnings.append("\(owner.entry.name): \(choice.name) has more than \(count) picks")
                break
            } else {
                answer.append(value)
            }
        }

        choices.append(Sheet.Choice(
            id: key,
            name: choice.name,
            source: Sheet.Reference(id: owner.entry.id, name: owner.entry.name),
            count: count,
            maximumEach: maximumEach,
            answer: answer,
            options: options,
        ))
        apply(answer: answer, choice: choice, key: key, owner: owner)
    }

    private mutating func apply(
        answer: [String],
        choice: Choice,
        key: ChoiceKey,
        owner: ActiveEntry,
    ) {
        for value in answer {
            switch choice.from {
            case .entries:
                guard let id = try? EntryID(string: value) else { continue }
                follow(
                    id: id,
                    source: owner.entry.name,
                    choice: key,
                    characterClass: owner.characterClass,
                    depth: owner.depth + 1,
                )
            case .proficiencies:
                guard let proficiency = try? Proficiency(string: value) else { continue }
                grants.append((.proficiency(proficiency), owner))
            case .abilityScores(let scores):
                guard let ability = Ability(rawValue: value) else { continue }
                abilityIncreases.append((ability, owner.entry.name, scores.maximumScore))
            case .weaponMasteries:
                guard let id = try? EntryID(string: value) else { continue }
                masteredWeapons.insert(id)
            case .options(let options):
                guard let option = options.first(where: { $0.id.string == value }) else { continue }
                apply(grants: option.grants, owner: owner)
            }
        }
    }

    private func options(source: ChoiceSource) -> [Sheet.Choice.Option] {
        switch source {
        case .entries(let filter):
            return options(content.entries.values.filter { filter.matches($0) })
        case .proficiencies(let proficiencies):
            return proficiencies.map { Sheet.Choice.Option(value: $0.string, name: $0.name) }
        case .abilityScores(let scores):
            return scores.abilities.map {
                Sheet.Choice.Option(value: $0.rawValue, name: $0.name)
            }
        case .weaponMasteries(let filter):
            return options(content.entries.values.filter {
                switch $0.details {
                case .weapon(let weapon): filter.matches(weapon)
                default: false
                }
            })
        case .options(let options):
            return options.map { Sheet.Choice.Option(value: $0.id.string, name: $0.name) }
        }
    }

    private func options(_ entries: [Entry]) -> [Sheet.Choice.Option] {
        entries.sorted { ($0.name, $0.id.string) < ($1.name, $1.id.string) }
            .map { Sheet.Choice.Option(value: $0.id.string, name: $0.name) }
    }

    /// Choices are resolved before abilities are known, so how many picks one
    /// gives can only depend on the abilities the character started with.
    private func context(owner: ActiveEntry) -> FormulaContext {
        FormulaContext(
            abilityModifiers: character.baseAbilities.mapValues { abilityModifier(score: $0) },
            proficiencyBonus: proficiencyBonus(level: character.level),
            level: character.level,
            classLevel: owner.level,
            spellModifier: 0,
            spellSaveDC: 0,
            scaling: { [content, character] reference in
                scalingValue(
                    reference: reference,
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
/// character's level in that class.
func scalingValue(
    reference: PartReference,
    owner: ActiveEntry,
    character: PlayerCharacter,
    content: Content,
) -> Amount {
    var entry = owner.entry
    var level = owner.level
    if let id = reference.entry, id != entry.id {
        guard let other = content.entries[id] else { return Amount() }
        entry = other
        level = character.classes.first { $0.id == id }?.level ?? owner.level
    }
    let values = entry.scaling.first { $0.id == reference.part }?.values ?? [:]
    guard let start = values.keys.filter({ $0 <= level }).max(), let value = values[start] else {
        return Amount()
    }
    // Scaling values can't refer to others, so the names are all numbers.
    return value.evaluate(context: FormulaContext(
        abilityModifiers: [:],
        proficiencyBonus: proficiencyBonus(level: character.level),
        level: character.level,
        classLevel: level,
        spellModifier: 0,
        spellSaveDC: 0,
        scaling: { _ in Amount() },
    ))
}
