import Foundation

struct SheetBuilder {
    private struct EquippedArmor {
        let name: String
        let armor: Armor
        /// None if it needs attunement and doesn't have it.
        let magicBonus: Int

        var armorClass: Int { armor.armorClass + magicBonus }
    }

    private let character: PlayerCharacter
    private let content: Content
    private let active: ActiveGrants
    private let proficiencyBonus: Int
    private let equipped: [CarriedItem]
    private let equippedArmor: [EquippedArmor]
    /// Those whose conditions are true.
    private var grants: [ActiveGrant] = []
    /// The modifiers in `grants`, which everything looks through.
    private var modifierGrants: [(modifier: Modifier, owner: ActiveEntry)] = []
    private var proficiencies: Set<Proficiency> = []
    private var expertise: Set<Proficiency> = []
    private var resources: [Sheet.Resource] = []
    private var spellSlots: [Sheet.SpellSlots] = []
    private var scores: [Ability: Sheet.Value] = [:]
    private var modifiers: [Ability: Int] = [:]
    /// Empty until they're known.
    private var speeds: [Movement: Int] = [:]
    private var warnings: [String]
    private var notices: [String] = []

    init(character: PlayerCharacter, content: Content, preliminaries: Preliminaries) {
        self.character = character
        self.content = content
        active = ActiveGrants(
            character: character,
            content: content,
            preliminaries: preliminaries,
        )
        warnings = active.warnings
        proficiencyBonus = FireballCore.proficiencyBonus(level: character.level)

        equipped = character.inventory.filter { $0.isEquipped && !$0.isElsewhere }
            .compactMap { CarriedItem(item: $0, content: content) }
        equippedArmor = equipped.compactMap { [active] in
            switch $0.details {
            case .armor(let armor):
                EquippedArmor(
                    name: $0.name,
                    armor: armor,
                    magicBonus: Self.magicBonus(item: $0, usual: armor.magicBonus, active: active),
                )
            default: nil
            }
        }

        notices = active.repeatedPicks

        for ability in Ability.allCases {
            var value = Sheet.Value()
            value.add("Base", character.baseAbilities[ability] ?? 10)
            for increase in active.abilityIncreases where increase.ability == ability {
                if value.total < increase.maximum {
                    value.add(increase.label, 1)
                } else {
                    warnings.append(
                        "\(increase.label): \(ability.name) can't go above \(increase.maximum)",
                    )
                }
            }
            scores[ability] = value
        }
        updateAbilityModifiers()
        findGrants()
        // These amounts can use modifiers from before they apply.
        scores = Dictionary(uniqueKeysWithValues: Ability.allCases.map { ability in
            (ability, modified(scores[ability] ?? Sheet.Value(), stat: .abilityScore(ability)))
        })
        updateAbilityModifiers()
        findGrants()
        for grant in grants.map({ $0.grant }) {
            switch grant {
            case .proficiency(let proficiency): proficiencies.insert(proficiency)
            case .expertise(let proficiency): expertise.insert(proficiency)
            default: break
            }
        }
        for proficiency in expertise.subtracting(proficiencies).sorted(by: { $0.name < $1.name }) {
            warnings.append("Expertise in \(proficiency.name) needs proficiency in it")
        }
        speeds[.walk] = speed().total
        // Those that use each other get the amounts from before that.
        for speed in otherSpeeds() { speeds[speed.id] = speed.feet.total }
        if character.classes.count > 1 { checkMulticlassing() }
        checkPrerequisites()
    }

    private static func magicBonus(item: CarriedItem, usual: Int?, active: ActiveGrants) -> Int {
        // Magic that needs attunement does nothing without it.
        guard item.isActive else { return 0 }
        let owner = active.entries.first { $0.entry.id == item.entry.id }
        let extra = owner.flatMap {
            item.extraMagicBonus?.evaluate(context: active.context(owner: $0)).bonus
        }
        return (usual ?? 0) + (extra ?? 0)
    }

    /// For building it again with what this found.
    var preliminaries: Preliminaries {
        Preliminaries(
            abilityModifiers: modifiers,
            spellTags: active.spellTags,
            proficiencies: proficiencies,
            replaced: active.replaced,
        )
    }

    private mutating func checkMulticlassing() {
        for characterClass in character.classes {
            guard
                let entry = content.entries[characterClass.id],
                case .characterClass(let details) = entry.details,
                !details.primaryAbilities.isEmpty
            else { continue }
            let abilities = details.primaryAbilities
            let highEnough = abilities.filter { scores[$0]?.total ?? 0 >= 13 }
            let isAllowed = details.needsAllPrimaryAbilities
                ? highEnough == abilities : !highEnough.isEmpty
            if !isAllowed {
                let names = abilities.map { $0.name }
                    .joined(separator: details.needsAllPrimaryAbilities ? " and " : " or ")
                warnings.append("Multiclassing with \(entry.name) needs 13 \(names)")
            }
        }
    }

    private mutating func checkPrerequisites() {
        for entry in active.entries.map({ $0.entry }) {
            guard let needs = entry.details.prerequisites else { continue }
            var missing: [String] = []
            if
                !needs.abilities.isEmpty,
                !needs.abilities.contains(where: { scores[$0]?.total ?? 0 >= needs.minimumScore })
            {
                let names = needs.abilities.map { $0.name }.joined(separator: " or ")
                missing.append("\(needs.minimumScore) \(names)")
            }
            missing += needs.proficiencies.filter { !proficiencies.contains($0) }
                .map { "proficiency in \($0.name)" }
            if
                !needs.entries.isEmpty,
                !active.entries.contains(where: { needs.entries.contains($0.entry.id) })
            {
                missing.append(needs.entries.map { content.name(id: $0) }.joined(separator: " or "))
            }
            guard !missing.isEmpty else { continue }
            let warning = "\(entry.name) needs \(missing.formatted(.list(type: .and)))"
            // Some can be taken more than once.
            if !warnings.contains(warning) { warnings.append(warning) }
        }
    }

    private mutating func updateAbilityModifiers() {
        modifiers = scores.mapValues { abilityModifier(score: $0.total) }
    }

    mutating func build() -> Sheet {
        findResources()
        spellSlots = findSpellSlots()
        let skills = Skill.allCases.map { skill(skill: $0) }
        let spells = spells()
        let inventory = inventory()
        let armorClass = armorClass()
        return Sheet(
            id: character.id,
            name: character.name,
            level: character.level,
            classes: classes(),
            race: reference(id: character.race),
            subrace: reference(id: character.subrace(content: content)?.id),
            background: reference(id: character.background),
            proficiencyBonus: proficiencyBonus,
            abilities: Ability.allCases.map { ability(ability: $0) },
            skills: skills,
            passivePerception: passivePerception(skills: skills),
            armorClass: armorClass,
            initiative: modified(
                abilityValue(.dex),
                stats: [.initiative, .abilityCheck(.dex), .abilityCheck(nil)],
            ),
            initiativeMode: rollMode(
                [.initiative, .abilityCheck(.dex), .abilityCheck(nil)],
                disadvantages: armorDisadvantages(ability: .dex),
            ),
            speed: speed(),
            otherSpeeds: otherSpeeds(),
            senses: Sense.allCases.compactMap { sense in
                let range = modified(Sheet.Value(), stat: .sense(sense), order: [.atLeast, .add, .set])
                return range.total > 0 ? Sheet.SenseRange(id: sense, feet: range) : nil
            },
            hitPoints: hitPoints(),
            resistances: resistances(),
            immunities: immunities(),
            conditionImmunities: conditionImmunities(),
            proficiencies: proficiencySummary(),
            attacksPerAction: modified(Sheet.Value("Base", 1), stat: .attacksPerAction).total,
            attacks: attacks(),
            actions: actions(),
            effects: active.effects.map {
                Sheet.Effect(
                    id: $0.id,
                    name: $0.name,
                    source: Sheet.Reference(id: $0.owner.entry.id, name: $0.owner.entry.name),
                    isActive: $0.isActive,
                    isApplied: $0.isApplied,
                    outlastsRest: $0.outlastsRest,
                )
            },
            spells: spells,
            givenSpells: givenSpells(),
            spellcasting: spellcasting(),
            featureDCs: featureDCs(),
            spellSlots: spellSlots,
            resources: resources,
            features: features(),
            growth: growth(),
            slotGrowth: slotGrowth(),
            prose: prose(),
            inventory: inventory,
            inventoryTabs: (character.inventoryTabs ?? []).map { tab in
                Sheet.InventoryTab(
                    id: tab.id,
                    name: tab.name,
                    weight: Self.weight(inventory, tab: tab.id),
                )
            },
            maximumAttunements: maximumAttunements,
            infusions: infusions(),
            maximumInfusedItems: maximumInfusedItems,
            carriedWeight: Self.weight(inventory, tab: nil),
            coins: character.coins,
            choices: active.choices,
            notes: character.notes,
            backstory: character.backstory,
            description: character.description,
            notesTab: character.notesTab,
            layout: character.layout,
            appearance: character.appearance,
            isMissingContent: !active.missing.isEmpty,
            warnings: warnings,
            notices: notices,
        )
    }

    // MARK: - Formulas and modifiers

    private func context(owner: ActiveEntry) -> FormulaContext {
        let ability = spellcastingAbility(owner: owner)
        let spellModifier = ability.map { modifiers[$0] ?? 0 } ?? 0
        return FormulaContext(
            abilityModifiers: modifiers,
            proficiencyBonus: proficiencyBonus,
            level: character.level,
            classLevel: owner.level,
            spellModifier: spellModifier,
            spellSaveDC: 0,
            speeds: speeds,
            attunedItems: character.attunedItems,
            scaling: { [character, content, active] reference in
                let reference = active.resolve(reference)
                return scalingValue(
                    reference: reference,
                    owner: owner,
                    character: character,
                    content: content,
                    isLowest: reference.entry.map { id in
                        id != owner.entry.id && !active.entries.contains { $0.entry.id == id }
                    } ?? false,
                )
            },
        )
    }

    /// Like `context`, with the spell save DC. That can itself be modified, so
    /// modifiers don't get to use it.
    private func fullContext(owner: ActiveEntry) -> FormulaContext {
        var context = context(owner: owner)
        context.spellSaveDC = spellSaveDC(owner: owner, spellModifier: context.spellModifier).total
        return context
    }

    private func spellSaveDC(owner: ActiveEntry, spellModifier: Int) -> Sheet.Value {
        var dc = Sheet.Value("Base", 8)
        dc.add("Spellcasting", spellModifier)
        dc.add("Proficiency", proficiencyBonus)
        // A class's own bonuses are only for its spells.
        return modified(dc, stats: [.spellSaveDC], spellsOf: owner)
    }

    private func spellAttack(owner: ActiveEntry, spellModifier: Int) -> Sheet.Value {
        var value = Sheet.Value("Spellcasting", spellModifier)
        value.add("Proficiency", proficiencyBonus)
        return modified(value, stats: [.spellAttack], spellsOf: owner)
    }

    /// The ability for the class the entry came from, or else the first class
    /// that casts spells.
    private func spellcastingAbility(owner: ActiveEntry) -> Ability? {
        owner.spellcastingAbility
            ?? casterClasses.first { $0.id == owner.characterClass }?.spellcasting.ability
            ?? casterClasses.first?.spellcasting.ability
    }

    private typealias CasterClass = (id: EntryID, level: Int, spellcasting: Spellcasting)

    /// Classes that cast spells, or whose subclass does.
    private var casterClasses: [CasterClass] {
        character.classes.compactMap { characterClass in
            let spellcasting = active.entries.lazy
                .filter { $0.characterClass == characterClass.id }
                .compactMap { active -> Spellcasting? in
                    switch active.entry.details {
                    case .characterClass(let details): details.spellcasting
                    case .subclass(let details): details.spellcasting
                    default: nil
                    }
                }.first
            return spellcasting.map { (characterClass.id, characterClass.level, $0) }
        }
    }

    private func applies(_ condition: Condition) -> Bool {
        let worn = equippedArmor.map { $0.armor.category }
        return switch condition {
        case .wearingArmor: worn.contains { !$0.isShield }
        case .notWearingArmor: !worn.contains { !$0.isShield }
        case .notWearingHeavyArmor: !worn.contains(.heavy)
        case .notUsingShield: !worn.contains(.shield)
        case .slowedByArmor: slowingArmor != nil
        }
    }

    /// Has to run again when the scores change, since armor can need Strength.
    private mutating func findGrants() {
        grants = active.grants.filter { $0.conditions.allSatisfy { applies($0) } }
        modifierGrants = grants.compactMap { active in
            guard case .modifier(let modifier) = active.grant else { return nil }
            return (modifier, active.owner)
        }
    }

    private var slowingArmor: EquippedArmor? {
        guard let strength = scores[.str]?.total else { return nil }
        return equippedArmor.first { strength < $0.armor.strengthRequirement ?? 0 }
    }

    /// Whether it's one of these classes, or a copy of one.
    private func isClass(_ id: EntryID?, anyOf classes: [EntryID]) -> Bool {
        guard let id else { return false }
        return !Set(classes).isDisjoint(with: [id] + (content.entries[id]?.copiedFrom ?? []))
    }

    /// The modifiers to any of these stats that apply now. With `spellsOf`,
    /// leaves out those that aren't for spells from that entry's class.
    private func modifiers(
        stats: [Stat],
        spellsOf spellOwner: ActiveEntry? = nil,
    ) -> [(modifier: Modifier, label: String, amount: Int)] {
        modifierGrants.compactMap { modifier, owner in
            guard
                stats.contains(modifier.stat),
                spellOwner == nil || owner.characterClass == nil || owner.entry.details.item != nil
                || owner.characterClass == spellOwner?.characterClass,
                modifier.spellClasses.isEmpty
                || isClass(spellOwner?.characterClass, anyOf: modifier.spellClasses)
            else { return nil }
            let amount = modifier.amount.evaluate(context: context(owner: owner)).bonus
            return (modifier, owner.entry.name, amount)
        }
    }

    /// Adds bonuses, raises the total to the highest minimum, then replaces it
    /// if something sets it, unless `order` says otherwise.
    private func modified(
        _ value: Sheet.Value,
        stat: Stat,
        order: [Modifier.Operation] = [.add, .atLeast, .set],
    ) -> Sheet.Value {
        modified(value, stats: [stat], order: order)
    }

    private func modified(
        _ value: Sheet.Value,
        stats: [Stat],
        order: [Modifier.Operation] = [.add, .atLeast, .set],
        spellsOf spellOwner: ActiveEntry? = nil,
    ) -> Sheet.Value {
        var value = value
        let modifiers = modifiers(stats: stats, spellsOf: spellOwner)
        let highestSet = modifiers.filter { $0.modifier.operation == .set }.map { $0.amount }.max()
        for operation in order {
            for (modifier, label, amount) in modifiers where modifier.operation == operation {
                switch operation {
                case .add:
                    let room = modifier.maximum.map { max(0, $0 - value.total) } ?? amount
                    value.add(label, min(amount, room))
                case .atLeast:
                    if amount > value.total { value = Sheet.Value(label, amount) }
                case .set:
                    if amount == highestSet { value = Sheet.Value(label, amount) }
                }
            }
        }
        return value
    }

    /// What affects a roll that counts as any of `tests`. `ability` is the one
    /// an attack uses.
    private func rollMode(
        _ tests: [D20Test],
        ability: Ability? = nil,
        disadvantages: [String] = [],
        isProficient: Bool = false,
    ) -> Sheet.RollMode {
        var modes: Set<RollModeGrant.Mode> = disadvantages.isEmpty ? [] : [.disadvantage]
        var notes = disadvantages
        var total = Amount()
        var minimum: Int?
        func addNote(_ text: String, active: ActiveGrant) {
            let name = active.owner.entry.name
            notes.append("\(active.isSituational ? "Maybe: " : "")\(text) (\(name))")
        }
        for active in grants {
            let grant = active.grant
            let owner = active.owner
            switch grant {
            case .rollMode(let rollMode) where tests.contains(rollMode.on)
                && (rollMode.ability == nil || rollMode.ability == ability):
                if !active.isSituational { modes.insert(rollMode.mode) }
                addNote(rollMode.mode.name, active: active)
            case .rollBonus(let bonus) where tests.contains(bonus.on):
                let amount = bonus.amount.evaluate(context: context(owner: owner))
                if !active.isSituational { total = total + amount }
                addNote("Add \(amount.string)", active: active)
            case .rollMinimum(let roll) where tests.contains(roll.on)
                && (isProficient || !roll.needsProficiency):
                if !active.isSituational { minimum = max(minimum ?? 0, roll.minimum) }
                let text = "A d20 below \(roll.minimum) counts as \(roll.minimum)"
                addNote(text, active: active)
            default:
                continue
            }
        }
        return Sheet.RollMode(
            // Having both cancels out, however many there are.
            mode: modes.count == 1 ? modes.first : nil,
            bonus: total == Amount() ? nil : total,
            minimum: minimum,
            notes: notes,
        )
    }

    /// Reasons for Disadvantage that armor gives.
    private func armorDisadvantages(ability: Ability, isStealth: Bool = false) -> [String] {
        equippedArmor.compactMap { equipped in
            let isProficient = proficiencies.contains(.armor(equipped.armor.category))
            let needsProficiency = ability == .str || ability == .dex
            if !isProficient, needsProficiency {
                return "Disadvantage without proficiency (\(equipped.name))"
            }
            if isStealth, equipped.armor.hasStealthDisadvantage {
                return "Disadvantage (\(equipped.name))"
            }
            return nil
        }
    }

    private func abilityValue(_ ability: Ability) -> Sheet.Value {
        Sheet.Value(ability.name, modifiers[ability] ?? 0)
    }

    // MARK: - Character

    private func reference(id: EntryID?) -> Sheet.Reference? {
        id.map { Sheet.Reference(id: $0, name: content.name(id: $0)) }
    }

    private func classes() -> [Sheet.ClassSummary] {
        character.classes.map {
            Sheet.ClassSummary(
                id: $0.id,
                name: content.name(id: $0.id),
                level: $0.level,
                hitDie: hitDie(id: $0.id),
                hitDiceUsed: min($0.level, character.hitDiceUsed[$0.id] ?? 0),
            )
        }
    }

    private func hitDie(id: EntryID) -> Int {
        switch content.entries[id]?.details {
        case .characterClass(let characterClass): characterClass.hitDie
        default: 8
        }
    }

    private func ability(ability: Ability) -> Sheet.AbilitySummary {
        let isProficient = proficiencies.contains(.savingThrow(ability))
        var save = abilityValue(ability)
        if isProficient { save.add("Proficiency", proficiencyBonus) }
        return Sheet.AbilitySummary(
            id: ability,
            score: scores[ability] ?? Sheet.Value(),
            modifier: modifiers[ability] ?? 0,
            check: modified(
                abilityValue(ability),
                stats: [.abilityCheck(ability), .abilityCheck(nil), .untrainedChecks],
            ),
            checkMode: rollMode(
                [.abilityCheck(ability), .abilityCheck(nil)],
                disadvantages: armorDisadvantages(ability: ability),
            ),
            save: modified(save, stats: [.savingThrow(ability), .savingThrow(nil)]),
            saveMode: rollMode(
                [.savingThrow(ability), .savingThrow(nil)],
                disadvantages: armorDisadvantages(ability: ability),
                isProficient: isProficient,
            ),
            isSaveProficient: isProficient,
        )
    }

    private func skill(skill: Skill) -> Sheet.SkillSummary {
        let isProficient = proficiencies.contains(.skill(skill))
        let isExpert = isProficient && expertise.contains(.skill(skill))
        var bonus = abilityValue(skill.ability)
        if isProficient { bonus.add("Proficiency", proficiencyBonus) }
        if isExpert { bonus.add("Expertise", proficiencyBonus) }
        let stats: [Stat] = [
            .skill(skill),
            .abilityCheck(skill.ability),
            .abilityCheck(nil),
        ]
        return Sheet.SkillSummary(
            id: skill,
            name: skill.name,
            ability: skill.ability,
            bonus: modified(bonus, stats: isProficient ? stats : stats + [.untrainedChecks]),
            mode: rollMode(
                [.skill(skill), .abilityCheck(skill.ability), .abilityCheck(nil)],
                disadvantages: armorDisadvantages(
                    ability: skill.ability,
                    isStealth: skill == .stealth,
                ),
                isProficient: isProficient,
            ),
            isProficient: isProficient,
            isExpert: isExpert,
        )
    }

    private func passivePerception(skills: [Sheet.SkillSummary]) -> Sheet.Value {
        var value = Sheet.Value("Base", 10)
        guard let perception = skills.first(where: { $0.id == .perception }) else { return value }
        value.add("Perception", perception.bonus.total)
        switch perception.mode.mode {
        case .advantage: value.add("Advantage", 5)
        case .disadvantage: value.add("Disadvantage", -5)
        case nil: break
        }
        return value
    }

    private func hitPoints() -> Sheet.HitPoints {
        let levels = hitPointLevels()
        let constitution = modifiers[.con] ?? 0
        var maximum = Sheet.Value()
        for characterClass in character.classes {
            let amounts = levels.filter { $0.characterClass == characterClass.id }
                .map { $0.amount }
            maximum.add(content.name(id: characterClass.id), amounts.reduce(0, +))
        }
        // Each level gives at least 1.
        maximum.add("Constitution", levels.reduce(0) { $0 + max(1 - $1.amount, constitution) })
        maximum = atLeastOne(modified(maximum, stat: .hitPointMaximum))
        let usual = maximum.total
        if let modifier = character.hitPointModifier {
            maximum.add("Modifier", modifier)
            maximum = atLeastOne(maximum)
        }
        if let override = character.hitPointOverride { maximum = Sheet.Value("Override", override) }
        let isChanged = character.hitPointModifier != nil || character.hitPointOverride != nil
        return Sheet.HitPoints(
            maximum: maximum,
            usualMaximum: isChanged ? usual : nil,
            modifier: character.hitPointModifier,
            override: character.hitPointOverride,
            current: max(0, maximum.total - character.damageTaken),
            temporary: character.temporaryHitPoints,
            levels: levels,
        )
    }

    private func atLeastOne(_ maximum: Sheet.Value) -> Sheet.Value {
        maximum.total < 1 ? Sheet.Value("Minimum", 1) : maximum
    }

    /// The character's first level gives the most the die can roll, and others
    /// what the player rolled, or the average, rounded up.
    private func hitPointLevels() -> [Sheet.HitPoints.Level] {
        character.classes.enumerated().flatMap { index, characterClass in
            let die = hitDie(id: characterClass.id)
            return (0..<characterClass.level).map { offset in
                let level = offset + 1
                let isFirst = index == 0 && level == 1
                let usual = isFirst ? die : die / 2 + 1
                return Sheet.HitPoints.Level(
                    characterClass: characterClass.id,
                    level: level,
                    die: die,
                    usual: usual,
                    amount: isFirst ? usual : characterClass.hitPoints?[level] ?? usual,
                    isFixed: isFirst,
                )
            }
        }
    }

    private func resistances() -> [DamageType] {
        let types = Set(grants.map { $0.grant }.compactMap { grant -> DamageType? in
            switch grant {
            case .resistance(let type): type
            default: nil
            }
        })
        return DamageType.allCases.filter { types.contains($0) }
    }

    private func immunities() -> [DamageType] {
        let types = Set(grants.map { $0.grant }.compactMap { grant -> DamageType? in
            switch grant {
            case .immunity(let type): type
            default: nil
            }
        })
        return DamageType.allCases.filter { types.contains($0) }
    }

    private func conditionImmunities() -> [String] {
        let conditions = Set(grants.map { $0.grant }.compactMap { grant -> StatusCondition? in
            switch grant {
            case .conditionImmunity(let condition): condition
            default: nil
            }
        })
        return StatusCondition.allCases.filter { conditions.contains($0) }.map { $0.name }
    }

    private func proficiencySummary() -> Sheet.Proficiencies {
        var summary = Sheet.Proficiencies()
        for proficiency in proficiencies.sorted(by: { $0.name < $1.name }) {
            switch proficiency {
            case .weapon, .martialWeapons, .namedWeapon: summary.weapons.append(proficiency.name)
            case .armor: summary.armor.append(proficiency.name)
            case .tool:
                let isExpert = expertise.contains(proficiency)
                summary.tools.append(proficiency.name + (isExpert ? " (Expertise)" : ""))
            case .language: summary.languages.append(proficiency.name)
            case .savingThrow, .skill: break
            }
        }
        return summary
    }

    private func features() -> [Sheet.Feature] {
        let prose = prose()
        return active.entries.compactMap { active in
            let entry = active.entry
            let isShown = switch entry.details.kind {
            case .classFeature, .racialTrait, .backgroundFeature, .feat, .rule:
                entry.id != ActiveGrants.ownID || prose[entry.id] != nil
            // Only to show their prose.
            case .characterClass, .subclass, .race, .subrace, .background: prose[entry.id] != nil
            case .weapon, .armor, .gear, .variant, .spell: false
            }
            guard isShown else { return nil }
            return Sheet.Feature(
                id: entry.id,
                name: entry.name,
                text: entry.text,
                source: active.source,
                characterClass: active.characterClass,
                level: active.gainedAt,
                parent: parent(of: active),
            )
        }
    }

    private func growth() -> [Sheet.Growth] {
        active.entries.flatMap { owner -> [Sheet.Growth] in
            let entry = owner.entry
            guard entry.details.item == nil else { return [] }
            let forChoices = scalingsForChoices(entry: entry)
            let level = character.classes.first { $0.id == owner.characterClass }?.level
                ?? character.level
            return entry.scaling.flatMap { scaling -> [Sheet.Growth] in
                // The character's level says nothing about when it went up in
                // one of several classes.
                let ownLevel = scaling.usesCharacterLevel ? character.level : owner.level
                guard ownLevel == level else { return [] }
                let usualName = scaling.name.hasPrefix(entry.name)
                    ? scaling.name : "\(entry.name) (\(scaling.name))"
                // What goes up, and the level it was gained at.
                let growing = forChoices.contains(scaling.id)
                    ? choicesCounted(scaling: scaling.id, owner: owner)
                    .map { (name: $0.name, gainedAt: $0.level) }
                    : [(name: usualName, gainedAt: owner.gainedAt)]
                return scaling.values.keys.sorted().flatMap { start -> [Sheet.Growth] in
                    guard start <= level else { return [] }
                    let from = scaling.value(level: start - 1, characterLevel: start - 1)
                    let to = scaling.value(level: start, characterLevel: start)
                    guard to.average > from.average else { return [] }
                    return growing.filter { start > $0.gainedAt }.map { Sheet.Growth(
                        source: Sheet.Reference(id: entry.id, name: entry.name),
                        name: $0.name,
                        characterClass: owner.characterClass,
                        level: start,
                        from: from,
                        to: to,
                    ) }
                }
            }
        }
    }

    /// The choices whose count is only this value. Leaves out those
    /// that the character doesn't have.
    private func choicesCounted(scaling: PartID, owner: ActiveEntry) -> [Sheet.Choice] {
        Entry.allGrants(owner.entry.grants).compactMap { grant in
            guard
                case .choice(let choice) = grant,
                case .scaling(let reference) = choice.count.expression,
                reference.part == scaling,
                reference.entry == nil || reference.entry == owner.entry.id
            else { return nil }
            let key = ChoiceKey(parent: owner.choice, entry: owner.entry.id, choice: choice.id)
            return active.choices.first { $0.id == key }
        }
    }

    /// Those that say how much there is to pick, or which spells.
    private func scalingsForChoices(entry: Entry) -> Set<PartID> {
        let formulas = Entry.allGrants(entry.grants).flatMap { grant -> [Formula?] in
            guard case .choice(let choice) = grant else { return [] }
            return switch choice.from {
            case .entries(let filter):
                [choice.count, filter.minimumSpellLevel, filter.maximumSpellLevel]
            case .proficiencies, .expertise, .spellcastingAbility, .abilityScores, .options:
                [choice.count]
            }
        }
        return Set(formulas.compactMap { $0 }.flatMap { $0.leaves }.compactMap { leaf in
            guard
                case .scaling(let reference) = leaf,
                reference.entry == nil || reference.entry == entry.id
            else { return nil }
            return reference.part
        })
    }

    /// Several classes add up to one set of slots, so none of their levels say
    /// when it grew. Pact Magic's are separate.
    private func slotGrowth() -> [Sheet.SlotGrowth] {
        let (pact, others) = casterClasses.reduce(into: ([CasterClass](), [CasterClass]())) {
            switch $1.spellcasting.slots {
            case .pact: $0.0.append($1)
            case .full, .half, .halfRoundedUp, .third: $0.1.append($1)
            }
        }
        return [pact, others].flatMap { classes -> [Sheet.SlotGrowth] in
            guard classes.count == 1, let caster = classes.first else { return [] }
            let isPact = caster.spellcasting.slots == .pact
            func slots(level: Int) -> [Int] {
                let slots = SpellSlots(classes: [(caster.spellcasting.slots, level)])
                guard isPact else { return slots.slots }
                return (1...5).map { $0 == slots.pactLevel ? slots.pactCount : 0 }
            }
            return (1...caster.level).compactMap { level in
                let old = slots(level: level - 1)
                let new = slots(level: level)
                // The first ones come with the feature.
                guard old.contains(where: { $0 > 0 }), old != new else { return nil }
                return Sheet.SlotGrowth(
                    characterClass: caster.id,
                    level: level,
                    isPact: isPact,
                    changes: new.enumerated().compactMap { index, count in
                        let before = index < old.count ? old[index] : 0
                        guard count != before else { return nil }
                        return Sheet.SlotGrowth.Change(slotLevel: index + 1, from: before, to: count)
                    },
                )
            }
        }
    }

    private func prose() -> [EntryID: [String]] {
        var prose: [EntryID: [String]] = [:]
        for active in grants {
            let grant = active.grant
            let owner = active.owner
            guard case .prose(let text) = grant else { continue }
            // Something can come from several places.
            if prose[owner.entry.id]?.contains(text) != true {
                prose[owner.entry.id, default: []].append(text)
            }
        }
        return prose
    }

    /// The feature that had the player pick this one.
    private func parent(of entry: ActiveEntry) -> EntryID? {
        guard
            entry.entry.details.kind.isFeature,
            let choice = active.choices.first(where: { $0.id == entry.choice }),
            choice.answer.contains(entry.entry.id.string)
        else { return nil }
        return switch content.entries[choice.source.id]?.details {
        case .classFeature, .racialTrait, .backgroundFeature, .feat: choice.source.id
        default: nil
        }
    }

    // MARK: - Armor and speed

    private mutating func armorClass() -> Sheet.Value {
        let dexterity = modifiers[.dex] ?? 0
        var best = Sheet.Value("Unarmored", 10)
        best.add("Dexterity", dexterity)
        for isShield in [false, true]
            where equippedArmor.count(where: { $0.armor.category.isShield == isShield }) > 1
        {
            warnings.append("You can only use one \(isShield ? "shield" : "suit of armor") at a time")
        }

        for (name, armor) in equippedArmor.map({ ($0.name, $0.armor) }) {
            if !proficiencies.contains(.armor(armor.category)) {
                warnings.append(
                    "You aren't proficient with \(name): disadvantage on Strength and"
                        + " Dexterity rolls, and you can't cast spells",
                )
            }
        }
        // Worn armor replaces the unarmored calculation, even if it's worse.
        let worn = equippedArmor.filter { !$0.armor.category.isShield }.map { equipped in
            var value = Sheet.Value(equipped.name, equipped.armorClass)
            switch equipped.armor.category {
            case .light: value.add("Dexterity", dexterity)
            case .medium: value.add("Dexterity", min(2, dexterity))
            case .heavy, .shield: break
            }
            return value
        }
        if let armor = worn.max(by: { $0.total < $1.total }) { best = armor }
        best = modified(best, stat: .armorClassBase)

        if
            let shield = equippedArmor.filter({ $0.armor.category.isShield })
                .max(by: { $0.armorClass < $1.armorClass })
        {
            best.add(shield.name, shield.armorClass)
        }
        return modified(best, stat: .armorClass)
    }

    private func speed() -> Sheet.Value {
        var speed = Sheet.Value("Base", 30)
        if
            let id = character.race,
            let entry = content.entries[id],
            case .race(let race) = entry.details
        {
            speed = Sheet.Value(entry.name, race.speed)
        }
        speed = modified(speed, stat: .speed(.walk), order: [.atLeast, .add])
        if let armor = slowingArmor {
            speed.add("\(armor.name) (needs Strength)", -10)
        }
        return modified(speed, stat: .speed(.walk), order: [.set])
    }

    private func otherSpeeds() -> [Sheet.Speed] {
        Movement.allCases.filter { $0 != .walk }.compactMap { movement in
            let speed = modified(
                Sheet.Value(),
                stat: .speed(movement),
                order: [.atLeast, .add, .set],
            )
            return speed.total > 0 ? Sheet.Speed(id: movement, feet: speed) : nil
        }
    }

    // MARK: - Attacks and actions

    private func attacks() -> [Sheet.Attack] {
        let hasShield = !applies(.notUsingShield)
        var attacks: [Sheet.Attack] = []
        var seen: Set<[EntryID]> = []
        // Of two copies, the attuned one counts.
        for item in equipped.filter({ $0.isActive }) + equipped.filter({ !$0.isActive })
            where seen.insert([item.entry.id, item.baseID]).inserted
        {
            guard case .weapon(let weapon) = item.details else { continue }
            let owner = active.entries.first { $0.entry.id == item.entry.id }
                ?? ActiveEntry(
                    entry: item.entry,
                    source: "",
                    choice: nil,
                    characterClass: nil,
                    level: character.level,
                    depth: 0,
                )
            let isTwoHanded = weapon.properties.contains(.twoHanded)
            attacks.append(attack(
                item: item,
                owner: owner,
                weapon: weapon,
                damage: weapon.damage.amount,
                isTwoHanded: isTwoHanded,
            ))
            if let versatile = weapon.versatileDamage, !hasShield, !isTwoHanded {
                attacks.append(attack(
                    item: item,
                    owner: owner,
                    weapon: weapon,
                    damage: versatile,
                    isTwoHanded: true,
                ))
            }
        }
        attacks.append(unarmedStrike())
        return attacks
    }

    private var criticalFrom: Int {
        max(2, 21 - modified(Sheet.Value("Base", 1), stat: .criticalRange).total)
    }

    private var isSmall: Bool {
        guard
            let id = character.race,
            case .race(let race) = content.entries[id]?.details
        else { return false }
        return (active.size ?? race.sizes.first) == .small
    }

    /// Such as `Longsword`, even for a magic one.
    private func baseName(item: CarriedItem, weapon: Weapon) -> String {
        weapon.baseWeapon ?? content.entries[item.baseID]?.name ?? item.name
    }

    private func isProficient(item: CarriedItem, weapon: Weapon) -> Bool {
        let name = baseName(item: item, weapon: weapon)
        if
            proficiencies.contains(.weapon(weapon.category))
            || proficiencies.contains(.namedWeapon(name)) { return true }
        return switch weapon.category {
        case .simple: false
        case .martial: weapon.properties.contains { proficiencies.contains(.martialWeapons($0)) }
        }
    }

    private func attack(
        item: CarriedItem,
        owner: ActiveEntry,
        weapon: Weapon,
        damage: Formula,
        isTwoHanded: Bool,
    ) -> Sheet.Attack {
        let strength = modifiers[.str] ?? 0
        let dexterity = modifiers[.dex] ?? 0
        var ability: Ability = if weapon.properties.contains(.finesse) {
            dexterity > strength ? .dex : .str
        } else {
            switch weapon.range {
            case .melee: .str
            case .ranged: .dex
            }
        }
        var damage = damage.evaluate(context: context(owner: owner))
        let name = baseName(item: item, weapon: weapon)
        for active in grants {
            let grant = active.grant
            let owner = active.owner
            guard
                case .weaponAbility(let grant) = grant,
                grant.weapons.isEmpty || grant.weapons.contains(where: { $0.matches(weapon, name: name) })
            else { continue }
            for option in grant.abilities where modifiers[option] ?? 0 > modifiers[ability] ?? 0 {
                ability = option
            }
            let option = grant.damage?.evaluate(context: context(owner: owner))
            if let option, option.average > damage.average { damage = option }
        }
        let magicBonus = Self.magicBonus(item: item, usual: weapon.magicBonus, active: active)

        var toHit = abilityValue(ability)
        if isProficient(item: item, weapon: weapon) { toHit.add("Proficiency", proficiencyBonus) }
        if magicBonus != 0 { toHit.add(item.entry.name, magicBonus) }
        toHit = modified(toHit, stat: .weaponAttack(weapon.range))

        var bonus = abilityValue(ability)
        if magicBonus != 0 { bonus.add(item.entry.name, magicBonus) }
        bonus = modified(bonus, stat: .weaponDamage(weapon.range))
        let extraDamage = extraDamage(item: item, weapon: weapon, ability: ability)

        var disadvantages = armorDisadvantages(ability: ability)
        if weapon.properties.contains(.heavy), isSmall {
            disadvantages.append("Disadvantage: too heavy for a Small character")
        }

        let reach = weapon.properties.contains(.reach) ? 10 : 5
        // Versatile weapons are only thrown with one hand.
        let isThrowable = !isTwoHanded || weapon.properties.contains(.twoHanded)
        let distance = isThrowable
            ? weapon.distance.map { "\($0.normal)/\($0.long) ft." } : nil
        let range = switch weapon.range {
        case .melee: ["\(reach) ft.", distance].compactMap { $0 }.joined(separator: " or ")
        case .ranged: distance ?? ""
        }
        return Sheet.Attack(
            name: item.name,
            entry: item.entry.id,
            toHit: toHit,
            mode: rollMode([.attack], ability: ability, disadvantages: disadvantages),
            criticalFrom: criticalFrom,
            damage: Sheet.Damage(
                amount: damage + Amount(bonus: bonus.total) + extraDamage.included,
                type: weapon.damage.type,
                perExtra: nil,
            ),
            extraDamage: extraDamage.separate,
            isTwoHanded: isTwoHanded,
            range: range,
            properties: weapon.properties.map { $0.name },
        )
    }

    /// More damage on a hit, for a weapon or an Unarmed Strike. Plain amounts
    /// of the same type that always apply are included in the attack's own.
    private func extraDamage(
        item: CarriedItem?,
        weapon: Weapon?,
        ability: Ability,
    ) -> (included: Amount, separate: [Sheet.ExtraDamage]) {
        var included = Amount()
        var separate: [Sheet.ExtraDamage] = []
        let attack: HitDamage.Attack = switch weapon?.range {
        case .melee: .melee
        case .ranged: .ranged
        case nil: .unarmed
        }
        for active in grants {
            let grant = active.grant
            let owner = active.owner
            guard
                case .hitDamage(let damage) = grant,
                damage.attacks.contains(attack),
                damage.ability == nil || damage.ability == ability
            else { continue }
            switch owner.entry.details {
            // A weapon's own only counts for that weapon.
            case .weapon, .variant: guard owner.entry.id == item?.entry.id else { continue }
            default: break
            }
            let amount = damage.amount.evaluate(context: context(owner: owner))
            // It can scale with a feature that the character doesn't have.
            guard amount != Amount() else { continue }
            if damage.damageType == nil, !active.isSituational, amount.dice.isEmpty {
                included = included + amount
                continue
            }
            separate.append(Sheet.ExtraDamage(
                source: Sheet.Reference(id: owner.entry.id, name: owner.entry.name),
                damage: Sheet.Damage(
                    amount: amount,
                    type: damage.damageType ?? weapon?.damage.type ?? .bludgeoning,
                    perExtra: nil,
                ),
                isSituational: active.isSituational,
            ))
        }
        return (included, separate)
    }

    /// What makes Unarmed Strikes better right now.
    private var unarmedStrikes: [(strike: UnarmedStrike, owner: ActiveEntry)] {
        grants.compactMap { active in
            let grant = active.grant
            let owner = active.owner
            guard
                case .unarmedStrike(let strike) = grant
            else { return nil }
            return (strike, owner)
        }
    }

    private var unarmedAbility: Ability {
        var ability = Ability.str
        for option in unarmedStrikes.flatMap({ $0.strike.abilities })
            where modifiers[option] ?? 0 > modifiers[ability] ?? 0
        {
            ability = option
        }
        return ability
    }

    private var unarmedToHit: Sheet.Value {
        var toHit = abilityValue(unarmedAbility)
        toHit.add("Proficiency", proficiencyBonus)
        return modified(toHit, stat: .unarmedAttack)
    }

    private var unarmedMode: Sheet.RollMode {
        let ability = unarmedAbility
        return rollMode(
            [.attack],
            ability: ability,
            disadvantages: armorDisadvantages(ability: ability),
        )
    }

    private func unarmedStrike() -> Sheet.Attack {
        let ability = unarmedAbility
        var damage = Amount(bonus: 1)
        for (strike, owner) in unarmedStrikes {
            let option = strike.damage.evaluate(context: context(owner: owner))
            if option.average > damage.average { damage = option }
        }
        let extraDamage = extraDamage(item: nil, weapon: nil, ability: ability)
        damage = damage + extraDamage.included + Amount(
            bonus: modified(abilityValue(ability), stat: .unarmedDamage).total,
        )
        if damage.dice.isEmpty { damage.bonus = max(0, damage.bonus) }
        return Sheet.Attack(
            name: "Unarmed Strike",
            entry: nil,
            toHit: unarmedToHit,
            mode: unarmedMode,
            criticalFrom: criticalFrom,
            damage: Sheet.Damage(amount: damage, type: .bludgeoning, perExtra: nil),
            extraDamage: extraDamage.separate,
            isTwoHanded: false,
            range: "5 ft.",
            properties: [],
        )
    }

    // MARK: - Resources and actions

    private mutating func findResources() {
        var seen: Set<PartReference> = []
        var found: [(id: PartReference, resource: Resource, owner: ActiveEntry)] = []
        for active in grants {
            let grant = active.grant
            let owner = active.owner
            guard case .resource(let resource) = grant else { continue }
            let id = PartReference(entry: owner.entry.id, part: resource.id)
            guard seen.insert(id).inserted else { continue }
            found.append((sharedID(id, resource: resource), resource, owner))
        }
        var ids: Set<PartReference> = []
        resources = found.map { $0.id }.filter { ids.insert($0).inserted }.map { id in
            let shared = found.filter { $0.id == id }
            var sum = 0
            var highest = 0
            var recovery: [Sheet.Resource.Recovery] = []
            for (_, resource, owner) in shared {
                let context = fullContext(owner: owner)
                let maximum = max(0, resource.maximum.evaluate(context: context).bonus)
                switch resource.pool?.combining {
                case .highest: highest = max(highest, maximum)
                case .sum, nil: sum += maximum
                }
                for item in resource.recovery where item.level ?? 0 <= owner.level {
                    let item = Sheet.Resource.Recovery(
                        on: item.on,
                        amount: item.amount?.evaluate(context: context),
                    )
                    if !recovery.contains(item) { recovery.append(item) }
                }
            }
            return Sheet.Resource(
                id: id,
                name: name(resource: shared[0].resource, entry: shared[0].owner.entry),
                sources: shared.map {
                    Sheet.Reference(id: $0.owner.entry.id, name: $0.owner.entry.name)
                },
                maximum: sum + highest,
                used: min(sum + highest, character.resourcesUsed[id] ?? 0),
                recovery: recovery,
            )
        }
    }

    /// An item's can be named only `Charges`, so it gets the item's name too,
    /// unless they start with the same word.
    private func name(resource: Resource, entry: Entry) -> String {
        func firstWord(_ name: String) -> Substring? { name.split(separator: " ").first }
        guard
            entry.details.item != nil,
            resource.pool == nil,
            firstWord(resource.name) != firstWord(entry.name)
        else { return resource.name }
        return "\(entry.name): \(resource.name)"
    }

    private func sharedID(_ id: PartReference, resource: Resource?) -> PartReference {
        resource?.pool.map { PartReference(entry: nil, part: $0.key) } ?? id
    }

    /// What a cost spends. Its pool counts even if the character has it from
    /// something else.
    private func resourceID(resource: PartReference, owner: ActiveEntry) -> PartReference {
        let reference = active.resolve(resource)
        let id = reference.entry ?? owner.entry.id
        let entry = id == owner.entry.id ? owner.entry : content.entries[id]
        let found = entry?.allGrants.lazy.compactMap { grant -> Resource? in
            guard case .resource(let resource) = grant else { return nil }
            return resource.id == reference.part ? resource : nil
        }.first
        return sharedID(PartReference(entry: id, part: reference.part), resource: found)
    }

    private func costs(
        _ costs: [Action.Cost],
        owner: ActiveEntry,
        context: FormulaContext,
    ) -> [Sheet.Action.Cost] {
        costs.map { cost in
            let id = resourceID(resource: cost.resource, owner: owner)
            let resource = resources.first { $0.id == id }
            let maximum = cost.maximumAmount.map {
                min($0.evaluate(context: context).bonus, resource.map { $0.maximum - $0.used } ?? 0)
            }
            return Sheet.Action.Cost(
                resource: id,
                name: resource?.name ?? missingName(resource: id) ?? id.string,
                amount: max(0, cost.amount.evaluate(context: context).bonus),
                maximumAmount: maximum,
                isMissing: resource == nil,
            )
        }
    }

    private func missingName(resource id: PartReference) -> String? {
        guard
            let resource = content.resource(id),
            let entry = id.entry.flatMap({ content.entries[$0] })
        else { return nil }
        return name(resource: resource, entry: entry)
    }

    private func canPay(_ costs: [Sheet.Action.Cost]) -> Bool {
        costs.allSatisfy { cost in
            resources.first { $0.id == cost.resource }.map { $0.maximum - $0.used >= cost.amount }
                ?? false
        }
    }

    /// By what they take, then in the order of what gives them.
    private func featureDCs() -> [Sheet.FeatureDC] {
        let spellcasting: [Formula.Expression] = [.variable(.spellDC), .variable(.spellMod)]
        var list: [Sheet.FeatureDC] = []
        for active in grants {
            let owner = active.owner
            guard
                case .action(let action) = active.grant,
                let save = action.save,
                !isPartOfCasting(action, owner: owner),
                !save.dc.leaves.contains(where: { spellcasting.contains($0) })
            else { continue }
            let name = owner.characterClass.map { content.name(id: $0) } ?? action.name
            let dc = save.dc.evaluate(context: fullContext(owner: owner)).bonus
            let source = Sheet.Reference(id: owner.entry.id, name: owner.entry.name)
            if let index = list.firstIndex(where: { $0.name == name && $0.dc == dc }) {
                guard !list[index].sources.contains(where: { $0.id == source.id }) else { continue }
                let sources = list[index].sources + [source]
                list[index] = Sheet.FeatureDC(name: name, sources: sources, dc: dc)
            } else {
                list.append(Sheet.FeatureDC(name: name, sources: [source], dc: dc))
            }
        }
        return list
    }

    private func actions() -> [Sheet.Action] {
        var seen: Set<PartReference> = []
        let actions: [Sheet.Action] = grants.compactMap { active in
            let grant = active.grant
            let owner = active.owner
            guard case .action(let action) = grant else { return nil }
            if isPartOfCasting(action, owner: owner) { return nil }
            let id = PartReference(entry: owner.entry.id, part: action.id)
            guard seen.insert(id).inserted else { return nil }
            return self.action(action, owner: owner, context: fullContext(owner: owner))
        }
        return Action.Activation.allCases.flatMap { activation in
            actions.filter { $0.activation == activation }
        }
    }

    /// A spell's own actions are shown with its castings. The ones in its
    /// effects are for afterward.
    private func isPartOfCasting(_ action: Action, owner: ActiveEntry) -> Bool {
        guard case .spell = owner.entry.details else { return false }
        return owner.entry.grants.contains { leveled in
            switch leveled.grant {
            case .action(let own): own.id == action.id
            default: false
            }
        }
    }

    /// `extra` is how many levels above its own a spell is cast at.
    private func action(
        _ action: Action,
        owner: ActiveEntry,
        context: FormulaContext,
        spellAttackBonus: Int? = nil,
        extra: Int = 0,
    ) -> Sheet.Action {
        func total(_ amount: Formula, perExtra: Formula?) -> Amount {
            amount.evaluate(context: context)
                + extra * (perExtra?.evaluate(context: context) ?? Amount())
        }
        let costs = costs(action.costs, owner: owner, context: context)
        let slots = slots(action.spellSlot)
        var damage = action.damage.map {
            Sheet.Damage(
                amount: total($0.amount, perExtra: $0.perExtra),
                type: $0.type,
                perExtra: $0.perExtra?.evaluate(context: context),
            )
        }
        let extraDamage = addSpellDamage(to: &damage, spell: owner)
        return Sheet.Action(
            id: PartReference(entry: owner.entry.id, part: action.id),
            name: action.name,
            source: Sheet.Reference(id: owner.entry.id, name: owner.entry.name),
            activation: action.activation,
            costs: costs,
            toHit: action.attack.map {
                if let spellAttackBonus { return Sheet.Value(owner.entry.name, spellAttackBonus) }
                return toHit(attack: $0, owner: owner, context: context)
            },
            attackRange: action.attack.map { $0.kind == .unarmed ? .melee : $0.range },
            mode: action.attack.map { mode(attack: $0) } ?? Sheet.RollMode(),
            attackCount: action.attack.map {
                max(1, $0.count?.evaluate(context: context).bonus ?? 1)
            },
            save: action.save.map {
                Sheet.Action.Save(
                    ability: $0.ability,
                    dc: $0.dc.evaluate(context: context).bonus,
                    isHalfOnSuccess: $0.isHalfOnSuccess,
                )
            },
            damage: damage,
            extraDamage: extraDamage,
            healing: action.healing.map {
                Sheet.Action.Healing(
                    amount: total($0.amount, perExtra: $0.perExtra),
                    perExtra: $0.perExtra?.evaluate(context: context),
                    isTemporary: $0.isTemporary,
                )
            },
            roll: action.roll.map { $0.evaluate(context: context) },
            effect: action.effect.map {
                let reference = active.resolve($0)
                return PartReference(entry: reference.entry ?? owner.entry.id, part: $0.part)
            }.flatMap { content.effect($0)?.effect.isForOthers == true ? nil : $0 },
            consumesItem: action.consumesItem,
            slots: slots,
            regains: action.regains.compactMap { gain in
                let id = resourceID(resource: gain.resource, owner: owner)
                guard let resource = resources.first(where: { $0.id == id }) else { return nil }
                return Sheet.Action.Gain(
                    resource: id,
                    name: resource.name,
                    amount: gain.amount.evaluate(context: context).bonus,
                    perExtra: gain.perExtra?.evaluate(context: context).bonus ?? 0,
                )
            },
            regainsSlots: action.regainsSlots.map {
                Sheet.Action.SlotGain(
                    maximumLevel: $0.maximumLevel.evaluate(context: context).bonus,
                    totalLevels: $0.totalLevels?.evaluate(context: context).bonus,
                    isPactOnly: $0.isPactOnly,
                )
            },
            isAvailable: canPay(costs) && (slots.isEmpty || slots.contains { $0.isAvailable })
                && (action.spellSlot == nil || !slots.isEmpty),
        )
    }

    /// The spell slots that could pay a cost.
    private func slots(_ cost: SlotCost?) -> [Sheet.Action.Slot] {
        guard let cost else { return [] }
        return spellSlots.filter { $0.level >= cost.minimumLevel && ($0.isPact || !cost.isPactOnly) }
            .map { slot in
                Sheet.Action.Slot(
                    id: slot.id,
                    name: slot.name,
                    level: slot.level,
                    extra: max(0, min(slot.level, cost.maximumCounted ?? 9) - cost.minimumLevel),
                    isAvailable: slot.used < slot.maximum,
                )
            }
    }

    private func toHit(
        attack: Action.Attack,
        owner: ActiveEntry,
        context: FormulaContext,
    ) -> Sheet.Value {
        if let bonus = attack.bonus {
            return Sheet.Value("Fixed", bonus.evaluate(context: context).bonus)
        }
        switch attack.kind {
        case .spell:
            return spellAttack(owner: owner, spellModifier: context.spellModifier)
        case .weapon:
            let usual: Ability = switch attack.range {
            case .melee: .str
            case .ranged: .dex
            }
            let isHigher = attack.ability.map { modifiers[$0] ?? 0 > modifiers[usual] ?? 0 } == true
            var value = abilityValue(isHigher ? attack.ability ?? usual : usual)
            value.add("Proficiency", proficiencyBonus)
            return modified(value, stat: .weaponAttack(attack.range))
        case .unarmed:
            return unarmedToHit
        }
    }

    private func mode(attack: Action.Attack) -> Sheet.RollMode {
        switch attack.kind {
        case .weapon, .spell: rollMode([.attack])
        case .unarmed: unarmedMode
        }
    }

    // MARK: - Spells

    private func spellcasting() -> [Sheet.Spellcasting] {
        func spellcasting(owner: ActiveEntry, ability: Ability) -> Sheet.Spellcasting {
            let spellModifier = modifiers[ability] ?? 0
            return Sheet.Spellcasting(
                source: Sheet.Reference(id: owner.entry.id, name: owner.entry.name),
                ability: ability,
                attack: spellAttack(owner: owner, spellModifier: spellModifier),
                attackMode: rollMode([.attack]),
                saveDC: spellSaveDC(owner: owner, spellModifier: spellModifier),
            )
        }
        var list: [Sheet.Spellcasting] = casterClasses.compactMap { caster in
            // Some classes only start casting at a later level.
            let slots = SpellSlots(classes: [(caster.spellcasting.slots, caster.level)])
            guard
                slots.pactCount > 0 || slots.slots.contains(where: { $0 > 0 }),
                let owner = active.entries.first(where: { $0.entry.id == caster.id })
            else { return nil }
            return spellcasting(owner: owner, ability: caster.spellcasting.ability)
        }
        for owner in active.spellcasters {
            guard
                let ability = owner.spellcastingAbility,
                !list.contains(where: { $0.source.id == owner.entry.id })
            else { continue }
            let item = spellcasting(owner: owner, ability: ability)
            // Such as a wizard's high elf cantrip, which adds nothing to know.
            let isSame = list.contains {
                $0.ability == item.ability && $0.attack.total == item.attack.total
                    && $0.saveDC.total == item.saveDC.total
            }
            if !isSame { list.append(item) }
        }
        return list
    }

    private func findSpellSlots() -> [Sheet.SpellSlots] {
        let slots = SpellSlots(
            classes: casterClasses.map { ($0.spellcasting.slots, $0.level) },
        )
        var list = slots.slots.enumerated().map { index, maximum in
            Sheet.SpellSlots(
                level: index + 1,
                isPact: false,
                maximum: maximum,
                used: min(maximum, character.spellSlotsUsed[index + 1] ?? 0),
            )
        }
        if slots.pactCount > 0 {
            list.append(Sheet.SpellSlots(
                level: slots.pactLevel,
                isPact: true,
                maximum: slots.pactCount,
                used: min(slots.pactCount, character.pactSlotsUsed),
            ))
        }
        return list
    }

    /// Prepared spells, and those that features and items cast.
    private func spells() -> [Sheet.Spell] {
        var spells: [Sheet.Spell] = []
        for owner in active.entries {
            guard case .spell(let details) = owner.entry.details else { continue }
            let context = fullContext(owner: owner)
            func casting(
                _ id: String,
                name: String,
                level: Int,
                isAvailable: Bool = true,
            ) -> Sheet.Spell.Casting {
                Sheet.Spell.Casting(
                    id: id,
                    name: name,
                    level: level,
                    costs: [],
                    actions: spellActions(
                        owner: owner,
                        context: context,
                        extra: level - details.level,
                    ),
                    isAvailable: isAvailable,
                )
            }
            var castings: [Sheet.Spell.Casting] = []
            if details.level == 0 {
                castings.append(casting("free", name: "Cast", level: 0))
            } else {
                for slot in spellSlots where slot.level >= details.level {
                    var casting = casting(
                        slot.id,
                        name: slot.name,
                        level: slot.level,
                        isAvailable: slot.used < slot.maximum,
                    )
                    casting.slot = slot.id
                    castings.append(casting)
                }
                if details.isRitual, canCastRituals(characterClass: owner.characterClass) {
                    castings.append(casting("ritual", name: "Ritual", level: details.level))
                }
            }
            spells.append(Sheet.Spell(
                id: owner.entry.id,
                name: owner.entry.name,
                source: owner.source,
                details: details,
                castings: castings,
            ))
        }
        for active in grants {
            let grant = active.grant
            let owner = active.owner
            guard
                case .spell(let spell) = grant,
                let entry = content.entries[spell.spell],
                case .spell(let details) = entry.details
            else { continue }
            let castings = castings(spell: spell, entry: entry, details: details, owner: owner)
            if let index = spells.firstIndex(where: { $0.id == entry.id }) {
                spells[index].castings += castings
            } else {
                spells.append(Sheet.Spell(
                    id: entry.id,
                    name: entry.name,
                    source: owner.entry.name,
                    details: details,
                    castings: castings,
                ))
            }
        }
        for (id, owner) in active.ritualSpells {
            guard
                let entry = content.entries[id],
                case .spell(let details) = entry.details,
                details.isRitual
            else { continue }
            let spellOwner = ActiveEntry(
                entry: entry,
                source: owner.entry.name,
                choice: nil,
                characterClass: owner.characterClass,
                level: character.level,
                depth: 0,
                spellcastingAbility: owner.spellcastingAbility,
            )
            let casting = Sheet.Spell.Casting(
                id: "ritual",
                name: "Ritual",
                level: details.level,
                costs: [],
                actions: spellActions(
                    owner: spellOwner,
                    context: fullContext(owner: spellOwner),
                    extra: 0,
                ),
                isAvailable: true,
            )
            if let index = spells.firstIndex(where: { $0.id == id }) {
                if !spells[index].castings.contains(where: { $0.id == casting.id }) {
                    spells[index].castings.append(casting)
                }
            } else {
                spells.append(Sheet.Spell(
                    id: id,
                    name: entry.name,
                    source: owner.entry.name,
                    details: details,
                    castings: [casting],
                ))
            }
        }
        for index in spells.indices { applyBonuses(to: &spells[index]) }
        return spells.sorted { ($0.details.level, $0.name) < ($1.details.level, $1.name) }
    }

    private func givenSpells() -> [Sheet.GivenSpell] {
        // Classes that prepare spells have a choice for it.
        let preparers = Set(active.choices.filter { $0.id.path.last?.part.string == "prepared" }
            .compactMap { $0.characterClass })
        var given: [Sheet.GivenSpell] = []
        for (id, owner, isKnown) in active.givenSpells where owner.entry.details.item == nil {
            guard
                let entry = content.entries[id],
                case .spell(let details) = entry.details,
                // Some can be cast in several ways.
                !given.contains(where: {
                    $0.id == id && $0.source.id == owner.entry.id && $0.level == owner.gainedAt
                })
            else { continue }
            let isPrepared = owner.characterClass.map { preparers.contains($0) } ?? false
            given.append(Sheet.GivenSpell(
                id: id,
                name: entry.name,
                source: Sheet.Reference(id: owner.entry.id, name: owner.entry.name),
                characterClass: owner.characterClass,
                level: owner.gainedAt,
                isAlwaysPrepared: isKnown && details.level > 0 && isPrepared,
            ))
        }
        return given
    }

    /// The bonuses for a spell, whatever damage it does.
    private func spellBonuses(
        id: EntryID,
        details: Spell,
        characterClass: EntryID?,
    ) -> [(bonus: SpellBonus, owner: ActiveEntry, isSituational: Bool)] {
        grants.compactMap { active in
            let grant = active.grant
            let owner = active.owner
            guard
                case .spellBonus(let bonus) = grant,
                bonus.spells.isEmpty || bonus.spells.contains(id),
                bonus.schools.isEmpty || bonus.schools.contains(details.school),
                !bonus.isCantripOnly || details.level == 0,
                !bonus.isClassOnly
                || characterClass != nil && characterClass == owner.characterClass
            else { return nil }
            return (bonus, owner, active.isSituational)
        }
    }

    /// Adds plain amounts to the damage they're for, and returns the others.
    private func addSpellDamage(
        to damage: inout [Sheet.Damage],
        spell: ActiveEntry,
    ) -> [Sheet.ExtraDamage] {
        guard case .spell(let details) = spell.entry.details else { return [] }
        var separate: [Sheet.ExtraDamage] = []
        let bonuses = spellBonuses(
            id: spell.entry.id,
            details: details,
            characterClass: spell.characterClass,
        )
        for (bonus, owner, isSituational) in bonuses {
            guard
                let formula = bonus.damage,
                let index = damage.firstIndex(where: { damage in
                    bonus.damageTypes.isEmpty
                        || damage.type.map { bonus.damageTypes.contains($0) } ?? false
                })
            else { continue }
            let amount = formula.evaluate(context: context(owner: owner))
            let old = damage[index]
            if !isSituational, amount.dice.isEmpty {
                damage[index] = Sheet.Damage(
                    amount: old.amount + amount,
                    type: old.type,
                    perExtra: old.perExtra,
                )
            } else {
                separate.append(Sheet.ExtraDamage(
                    source: Sheet.Reference(id: owner.entry.id, name: owner.entry.name),
                    damage: Sheet.Damage(amount: amount, type: old.type, perExtra: nil),
                    isSituational: isSituational,
                ))
            }
        }
        return separate
    }

    private func applyBonuses(to spell: inout Sheet.Spell) {
        let characterClass = active.entries.first { $0.entry.id == spell.id }?.characterClass
        let bonuses = spellBonuses(
            id: spell.id,
            details: spell.details,
            characterClass: characterClass,
        )
        for (bonus, owner, isSituational) in bonuses {
            if let range = bonus.range, !isSituational {
                spell.details.range = range
            } else if bonus.range != nil || bonus.damage == nil {
                let source = Sheet.Reference(id: owner.entry.id, name: owner.entry.name)
                spell.alsoAffectedBy.append(Sheet.Spell.Influence(
                    source: source,
                    isSituational: isSituational,
                ))
            }
        }
    }

    private func canCastRituals(characterClass id: EntryID?) -> Bool {
        guard
            let id,
            case .characterClass(let characterClass) = content.entries[id]?.details
        else { return false }
        return characterClass.spellcasting?.canCastRituals ?? false
    }

    /// One, or one for each slot it can use.
    private func castings(
        spell: SpellGrant,
        entry: Entry,
        details: Spell,
        owner: ActiveEntry,
    ) -> [Sheet.Spell.Casting] {
        var caster = owner
        caster.spellcastingAbility = spell.ability ?? owner.spellcastingAbility
        let ownerContext = fullContext(owner: caster)
        let level = min(
            9,
            max(details.level, spell.castingLevel?.evaluate(context: ownerContext).bonus ?? 0),
        )
        let costs = costs(spell.costs, owner: owner, context: ownerContext)
        // The spell's own formulas, with the caster's ability.
        let spellOwner = ActiveEntry(
            entry: entry,
            source: owner.entry.name,
            choice: nil,
            characterClass: owner.characterClass,
            level: character.level,
            depth: 0,
            spellcastingAbility: caster.spellcastingAbility,
        )
        var context = fullContext(owner: spellOwner)
        if let dc = spell.dc { context.spellSaveDC = dc.evaluate(context: ownerContext).bonus }
        let id = PartReference(entry: owner.entry.id, part: spell.id).string
        func casting(level: Int, slot: Sheet.Action.Slot?) -> Sheet.Spell.Casting {
            Sheet.Spell.Casting(
                id: slot.map { "\(id)/\($0.id)" } ?? id,
                name: [owner.entry.name, slot?.name].compactMap { $0 }.joined(separator: ": "),
                level: level,
                slot: slot?.id,
                costs: costs,
                actions: spellActions(
                    owner: spellOwner,
                    context: context,
                    extra: level - details.level,
                    attackBonus: spell.attackBonus?.evaluate(context: ownerContext).bonus,
                ),
                isAvailable: canPay(costs) && slot?.isAvailable != false,
            )
        }
        guard spell.spellSlot != nil else { return [casting(level: level, slot: nil)] }
        return slots(spell.spellSlot).filter { $0.level >= details.level }
            .map { casting(level: $0.level, slot: $0) }
    }

    private func spellActions(
        owner: ActiveEntry,
        context: FormulaContext,
        extra: Int,
        attackBonus: Int? = nil,
    ) -> [Sheet.Action] {
        owner.entry.grants.compactMap { leveled in
            switch leveled.grant {
            case .action(let action):
                self.action(
                    action,
                    owner: owner,
                    context: context,
                    spellAttackBonus: attackBonus,
                    extra: extra,
                )
            default: nil
            }
        }
    }

    // MARK: - Inventory

    private var maximumAttunements: Int {
        modified(Sheet.Value("Base", 3), stat: .attunements).total
    }

    private static func weight(_ items: [Sheet.Item], tab: UUID?) -> Double {
        items.filter { $0.tab == tab }.reduce(0) { $0 + $1.weight }
    }

    private mutating func inventory() -> [Sheet.Item] {
        if character.attunedItems > maximumAttunements {
            warnings.append("You can only attune to \(maximumAttunements) items")
        }
        checkInfusions()
        let tabs = Set((character.inventoryTabs ?? []).map { $0.id })
        return character.inventory.map { item in
            let carried = CarriedItem(item: item, content: content)
            let entry = carried?.entry
            let details = carried?.details.item
            return Sheet.Item(
                id: item.id,
                entry: item.item,
                base: item.base,
                name: item.name ?? carried?.name ?? item.item.map { content.name(id: $0) } ?? "",
                text: entry?.text ?? "",
                kind: carried?.details.kind,
                quantity: item.quantity,
                weight: item.isElsewhere ? 0 : Double(item.quantity) * (details?.weight ?? 0),
                isEquipped: item.isEquipped,
                requiresAttunement: details?.requiresAttunement ?? false,
                isAttuned: item.isAttuned,
                canEquip: item.isEquipped || carried?.worksWhenEquipped == true,
                infusion: item.infusion.map {
                    Sheet.Item.Infusion(
                        feature: Sheet.Reference(
                            id: $0.feature,
                            name: content.name(id: $0.feature),
                        ),
                        returns: $0.isOwnItem ? reference(id: item.base) : nil,
                        isCarriedByOther: $0.isCarriedByOther,
                    )
                },
                note: item.note,
                tab: item.tab.flatMap { tabs.contains($0) ? $0 : nil },
            )
        }
    }

    // MARK: - Infusions

    private var maximumInfusedItems: Sheet.Value {
        modified(Sheet.Value(), stat: .infusedItems)
    }

    private func infusions() -> [Sheet.Infusion] {
        var infusions: [Sheet.Infusion] = []
        for active in grants {
            let grant = active.grant
            let owner = active.owner
            guard case .infusion(let infusion) = grant else { continue }
            let items = infusion.items.compactMap { content.entries[$0] }
                .map { Sheet.Reference(id: $0.id, name: $0.name) }
            if let index = infusions.firstIndex(where: { $0.id == owner.entry.id }) {
                infusions[index].items += items
            } else {
                infusions.append(Sheet.Infusion(
                    id: owner.entry.id,
                    name: owner.entry.name,
                    items: items,
                ))
            }
        }
        return infusions
    }

    private mutating func checkInfusions() {
        // It might only seem wrong because of what's missing.
        guard active.missing.isEmpty else { return }
        let infused = character.inventory.compactMap { $0.infusion }
        let known = Set(infusions().map { $0.id })
        for infusion in infused where !known.contains(infusion.feature) {
            let name = content.name(id: infusion.feature)
            warnings.append("You don't know \(name) anymore, so end that infusion")
        }
        if infused.count > maximumInfusedItems.total {
            warnings.append("You can only have \(maximumInfusedItems.total) infused items at once")
        }
    }
}

// MARK: -

extension Sheet.Value {
    init(_ label: String, _ amount: Int) {
        self.init(parts: [Part(label: label, amount: amount)])
    }

    /// Leaves out parts that add nothing.
    mutating func add(_ label: String, _ amount: Int) {
        if amount != 0 { parts.append(Part(label: label, amount: amount)) }
    }
}
