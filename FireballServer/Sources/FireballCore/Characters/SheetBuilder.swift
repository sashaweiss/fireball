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
    private let equippedArmor: [EquippedArmor]
    private let proficiencies: Set<Proficiency>
    private let expertise: Set<Proficiency>
    private var scores: [Ability: Sheet.Value] = [:]
    private var modifiers: [Ability: Int] = [:]
    private var warnings: [String]

    init(character: PlayerCharacter, content: Content) {
        self.character = character
        self.content = content
        active = ActiveGrants(character: character, content: content)
        warnings = active.warnings
        proficiencyBonus = FireballCore.proficiencyBonus(level: character.level)

        equippedArmor = character.inventory.filter { $0.isEquipped }.compactMap {
            guard let entry = content.entries[$0.item] else { return nil }
            switch entry.details {
            case .armor(let armor):
                let isActive = !armor.item.requiresAttunement || $0.isAttuned
                return EquippedArmor(
                    name: entry.name,
                    armor: armor,
                    magicBonus: isActive ? armor.magicBonus ?? 0 : 0,
                )
            default: return nil
            }
        }

        var proficiencies: Set<Proficiency> = []
        var expertise: Set<Proficiency> = []
        for (grant, _) in active.grants {
            switch grant {
            case .proficiency(let proficiency): proficiencies.insert(proficiency)
            case .expertise(let proficiency): expertise.insert(proficiency)
            default: break
            }
        }
        self.proficiencies = proficiencies
        self.expertise = expertise

        for ability in Ability.allCases {
            var value = Sheet.Value()
            value.add("Base", character.baseAbilities[ability] ?? 10)
            for increase in active.abilityIncreases where increase.ability == ability {
                if value.total < increase.maximum { value.add(increase.label, 1) }
            }
            scores[ability] = value
        }
        updateAbilityModifiers()
        // These amounts can use modifiers from before they apply.
        scores = Dictionary(uniqueKeysWithValues: Ability.allCases.map { ability in
            (ability, modified(scores[ability] ?? Sheet.Value(), stat: .abilityScore(ability)))
        })
        updateAbilityModifiers()
    }

    private mutating func updateAbilityModifiers() {
        modifiers = scores.mapValues { abilityModifier(score: $0.total) }
    }

    mutating func build() -> Sheet {
        let skills = Skill.allCases.map { skill(skill: $0) }
        let perception = skills.first { $0.id == .perception }?.bonus.total ?? 0
        let inventory = inventory()
        let armorClass = armorClass()
        let resources = resources()
        return Sheet(
            id: character.id,
            name: character.name,
            level: character.level,
            classes: classes(),
            species: reference(id: character.species),
            background: reference(id: character.background),
            proficiencyBonus: proficiencyBonus,
            abilities: Ability.allCases.map { ability(ability: $0) },
            skills: skills,
            passivePerception: 10 + perception,
            armorClass: armorClass,
            initiative: modified(abilityValue(.dex), stat: .initiative),
            speed: speed(),
            darkvision: modified(Sheet.Value(), stat: .darkvision, order: [.atLeast, .add]).total,
            hitPoints: hitPoints(),
            resistances: resistances(),
            proficiencies: proficiencySummary(),
            attacks: attacks(),
            actions: actions(resources: resources),
            resources: resources,
            features: features(),
            inventory: inventory,
            carriedWeight: inventory.reduce(0) { $0 + $1.weight },
            copper: character.copper,
            choices: active.choices,
            notes: character.notes,
            warnings: warnings,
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
            scaling: { [character, content] reference in
                scalingValue(
                    reference: reference,
                    owner: owner,
                    character: character,
                    content: content,
                )
            },
        )
    }

    /// Like `context`, with the spell save DC. That can itself be modified, so
    /// modifiers don't get to use it.
    private func fullContext(owner: ActiveEntry) -> FormulaContext {
        var context = context(owner: owner)
        var dc = Sheet.Value()
        dc.add("Base", 8 + proficiencyBonus + context.spellModifier)
        context.spellSaveDC = modified(dc, stat: .spellSaveDC).total
        return context
    }

    /// The ability for the class the entry came from, or else the first class
    /// that casts spells.
    private func spellcastingAbility(owner: ActiveEntry) -> Ability? {
        func ability(_ id: EntryID?) -> Ability? {
            guard let id, case .characterClass(let characterClass) = content.entries[id]?.details
            else { return nil }
            return characterClass.spellcastingAbility
        }
        return ability(owner.characterClass)
            ?? character.classes.lazy.compactMap { ability($0.id) }.first
    }

    private func applies(_ condition: Condition?) -> Bool {
        let wearsArmor = equippedArmor.contains { !$0.armor.category.isShield }
        return switch condition {
        case nil: true
        case .wearingArmor: wearsArmor
        case .notWearingArmor: !wearsArmor
        }
    }

    /// The modifiers to a stat that apply now.
    private func modifiers(stat: Stat) -> [(modifier: Modifier, label: String, amount: Int)] {
        active.grants.compactMap { grant, owner in
            guard
                case .modifier(let modifier) = grant,
                modifier.stat == stat,
                applies(modifier.condition)
            else { return nil }
            let amount = modifier.amount.evaluate(context: context(owner: owner)).bonus
            return (modifier, owner.entry.name, amount)
        }
    }

    /// Adds bonuses, then raises the total to the highest minimum, unless
    /// `order` says otherwise.
    private func modified(
        _ value: Sheet.Value,
        stat: Stat,
        order: [Modifier.Operation] = [.add, .atLeast],
    ) -> Sheet.Value {
        var value = value
        let modifiers = modifiers(stat: stat)
        for operation in order {
            for (modifier, label, amount) in modifiers where modifier.operation == operation {
                switch operation {
                case .add:
                    let room = modifier.maximum.map { max(0, $0 - value.total) } ?? amount
                    value.add(label, min(amount, room))
                case .atLeast:
                    if amount > value.total { value = Sheet.Value(label, amount) }
                }
            }
        }
        return value
    }

    private func abilityValue(_ ability: Ability) -> Sheet.Value {
        Sheet.Value(ability.name, modifiers[ability] ?? 0)
    }

    // MARK: - Character

    private func reference(id: EntryID?) -> Sheet.Reference? {
        id.map { Sheet.Reference(id: $0, name: content.entries[$0]?.name ?? $0.string) }
    }

    private func classes() -> [Sheet.ClassSummary] {
        character.classes.map {
            Sheet.ClassSummary(
                id: $0.id,
                name: content.entries[$0.id]?.name ?? $0.id.string,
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
            save: modified(save, stat: .savingThrow(ability)),
            isSaveProficient: isProficient,
        )
    }

    private func skill(skill: Skill) -> Sheet.SkillSummary {
        let isProficient = proficiencies.contains(.skill(skill))
        let isExpert = isProficient && expertise.contains(.skill(skill))
        var bonus = abilityValue(skill.ability)
        if isProficient { bonus.add("Proficiency", proficiencyBonus) }
        if isExpert { bonus.add("Expertise", proficiencyBonus) }
        return Sheet.SkillSummary(
            id: skill,
            name: skill.name,
            ability: skill.ability,
            bonus: modified(bonus, stat: .skill(skill)),
            isProficient: isProficient,
            isExpert: isExpert,
        )
    }

    private func hitPoints() -> Sheet.HitPoints {
        let constitution = modifiers[.con] ?? 0
        var maximum = Sheet.Value()
        var fromConstitution = 0
        for (index, characterClass) in character.classes.enumerated() {
            let die = hitDie(id: characterClass.id)
            let name = content.entries[characterClass.id]?.name ?? characterClass.id.string
            // The first level gives the most the die can roll, and others
            // the average, rounded up.
            let levels = index == 0 ? characterClass.level - 1 : characterClass.level
            let average = die / 2 + 1
            maximum.add(name, (index == 0 ? die : 0) + levels * average)
            // Each level gives at least 1.
            fromConstitution += levels * max(1 - average, constitution)
            if index == 0 { fromConstitution += max(1 - die, constitution) }
        }
        maximum.add("Constitution", fromConstitution)
        maximum = modified(maximum, stat: .hitPointMaximum)
        if maximum.total < 1 { maximum = Sheet.Value("Minimum", 1) }
        return Sheet.HitPoints(
            maximum: maximum,
            current: max(0, maximum.total - character.damageTaken),
            temporary: character.temporaryHitPoints,
        )
    }

    private func resistances() -> [DamageType] {
        let types = Set(active.grants.compactMap { grant, _ -> DamageType? in
            switch grant {
            case .resistance(let type): type
            default: nil
            }
        })
        return DamageType.allCases.filter { types.contains($0) }
    }

    private func proficiencySummary() -> Sheet.Proficiencies {
        var summary = Sheet.Proficiencies()
        for proficiency in proficiencies.sorted(by: { $0.name < $1.name }) {
            switch proficiency {
            case .weapon: summary.weapons.append(proficiency.name)
            case .armor: summary.armor.append(proficiency.name)
            case .tool: summary.tools.append(proficiency.name)
            case .language: summary.languages.append(proficiency.name)
            case .savingThrow, .skill: break
            }
        }
        return summary
    }

    private func features() -> [Sheet.Feature] {
        active.entries.compactMap { active in
            switch active.entry.details.kind {
            case .feature, .feat, .rule:
                active.entry.id == ActiveGrants.ownID ? nil : Sheet.Feature(
                    id: active.entry.id,
                    name: active.entry.name,
                    text: active.entry.text,
                    source: active.source,
                    isFullyAutomated: active.entry.isFullyAutomated,
                )
            case .characterClass, .subclass, .species, .background, .weapon, .armor, .gear, .spell:
                nil
            }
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
                warnings.append(armor.category.isShield
                    ? "\(name) gives no AC, because you aren't trained with shields"
                    : "You aren't trained with \(name): Disadvantage on Strength and"
                    + " Dexterity rolls, and you can't cast spells")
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
            proficiencies.contains(.armor(.shield)),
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
            let id = character.species,
            let entry = content.entries[id],
            case .species(let species) = entry.details
        {
            speed = Sheet.Value(entry.name, species.speed)
        }
        speed = modified(speed, stat: .speed)
        let strength = scores[.str]?.total ?? 0
        if let armor = equippedArmor.first(where: {
            strength < $0.armor.strengthRequirement ?? 0
        }) {
            speed.add("\(armor.name) (needs Strength)", -10)
        }
        return speed
    }

    // MARK: - Attacks and actions

    private func attacks() -> [Sheet.Attack] {
        let hasShield = equippedArmor.contains { $0.armor.category.isShield }
        var attacks: [Sheet.Attack] = []
        var seen: Set<EntryID> = []
        // Of two copies, the attuned one counts.
        let equipped = character.inventory.filter { $0.isEquipped }
        for item in equipped.filter({ $0.isAttuned }) + equipped.filter({ !$0.isAttuned })
            where seen.insert(item.item).inserted
        {
            guard
                let entry = content.entries[item.item],
                case .weapon(let weapon) = entry.details
            else { continue }
            let owner = active.entries.first { $0.entry.id == entry.id }
                ?? ActiveEntry(
                    entry: entry,
                    source: "",
                    choice: nil,
                    characterClass: nil,
                    level: character.level,
                    depth: 0,
                )
            let isTwoHanded = weapon.properties.contains(.twoHanded)
            attacks.append(attack(
                owner: owner,
                weapon: weapon,
                damage: weapon.damage.amount,
                isTwoHanded: isTwoHanded,
                isActive: !weapon.item.requiresAttunement || item.isAttuned,
            ))
            if let versatile = weapon.versatileDamage, !hasShield, !isTwoHanded {
                attacks.append(attack(
                    owner: owner,
                    weapon: weapon,
                    damage: versatile,
                    isTwoHanded: true,
                    isActive: !weapon.item.requiresAttunement || item.isAttuned,
                ))
            }
        }
        attacks.append(unarmedStrike())
        return attacks
    }

    private func attack(
        owner: ActiveEntry,
        weapon: Weapon,
        damage: Formula,
        isTwoHanded: Bool,
        isActive: Bool,
    ) -> Sheet.Attack {
        let strength = modifiers[.str] ?? 0
        let dexterity = modifiers[.dex] ?? 0
        let ability: Ability = if weapon.properties.contains(.finesse) {
            dexterity > strength ? .dex : .str
        } else {
            switch weapon.range {
            case .melee: .str
            case .ranged: .dex
            }
        }
        // Magic that needs attunement does nothing without it.
        let magicBonus = isActive ? weapon.magicBonus ?? 0 : 0

        var toHit = abilityValue(ability)
        if proficiencies.contains(.weapon(weapon.category)) {
            toHit.add("Proficiency", proficiencyBonus)
        }
        if magicBonus != 0 { toHit.add(owner.entry.name, magicBonus) }
        toHit = modified(toHit, stat: .weaponAttack(weapon.range))

        var bonus = abilityValue(ability)
        if magicBonus != 0 { bonus.add(owner.entry.name, magicBonus) }
        bonus = modified(bonus, stat: .weaponDamage(weapon.range))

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
            name: owner.entry.name,
            entry: owner.entry.id,
            toHit: toHit,
            damage: Sheet.Damage(
                amount: damage.evaluate(context: context(owner: owner))
                    + Amount(bonus: bonus.total),
                type: weapon.damage.type,
                perSlotLevel: nil,
            ),
            isTwoHanded: isTwoHanded,
            range: range,
            properties: weapon.properties.map { $0.name },
            mastery: active.masteredWeapons.contains(owner.entry.id)
                ? reference(id: weapon.mastery) : nil,
        )
    }

    private func unarmedStrike() -> Sheet.Attack {
        var toHit = abilityValue(.str)
        toHit.add("Proficiency", proficiencyBonus)
        return Sheet.Attack(
            name: "Unarmed Strike",
            entry: nil,
            toHit: toHit,
            damage: Sheet.Damage(
                amount: Amount(bonus: max(0, 1 + (modifiers[.str] ?? 0))),
                type: .bludgeoning,
                perSlotLevel: nil,
            ),
            isTwoHanded: false,
            range: "5 ft.",
            properties: [],
            mastery: nil,
        )
    }

    private func resources() -> [Sheet.Resource] {
        var seen: Set<PartReference> = []
        return active.grants.compactMap { grant, owner in
            guard case .resource(let resource) = grant else { return nil }
            let id = PartReference(entry: owner.entry.id, part: resource.id)
            guard seen.insert(id).inserted else { return nil }
            let context = fullContext(owner: owner)
            let maximum = max(0, resource.maximum.evaluate(context: context).bonus)
            return Sheet.Resource(
                id: id,
                name: resource.name,
                source: Sheet.Reference(id: owner.entry.id, name: owner.entry.name),
                maximum: maximum,
                used: min(maximum, character.resourcesUsed[id] ?? 0),
                recovery: resource.recovery.map {
                    Sheet.Resource.Recovery(
                        on: $0.on,
                        amount: $0.amount?.evaluate(context: context),
                    )
                },
            )
        }
    }

    private func actions(resources: [Sheet.Resource]) -> [Sheet.Action] {
        let resources = Dictionary(uniqueKeysWithValues: resources.map { ($0.id, $0) })
        var seen: Set<PartReference> = []
        return active.grants.compactMap { grant, owner in
            guard case .action(let action) = grant else { return nil }
            let id = PartReference(entry: owner.entry.id, part: action.id)
            guard seen.insert(id).inserted else { return nil }
            let context = fullContext(owner: owner)
            let costs = action.costs.map { cost in
                let id = PartReference(
                    entry: cost.resource.entry ?? owner.entry.id,
                    part: cost.resource.part,
                )
                return Sheet.Action.Cost(
                    resource: id,
                    name: resources[id]?.name ?? id.string,
                    amount: max(0, cost.amount.evaluate(context: context).bonus),
                )
            }
            return Sheet.Action(
                id: id,
                name: action.name,
                source: Sheet.Reference(id: owner.entry.id, name: owner.entry.name),
                activation: action.activation,
                costs: costs,
                toHit: action.attack.map { toHit(attack: $0, context: context) },
                save: action.save.map {
                    Sheet.Action.Save(
                        ability: $0.ability,
                        dc: $0.dc.evaluate(context: context).bonus,
                        isHalfOnSuccess: $0.isHalfOnSuccess,
                    )
                },
                damage: action.damage.map {
                    Sheet.Damage(
                        amount: $0.amount.evaluate(context: context),
                        type: $0.type,
                        perSlotLevel: $0.perSlotLevel?.evaluate(context: context),
                    )
                },
                healing: action.healing.map {
                    Sheet.Action.Healing(
                        amount: $0.amount.evaluate(context: context),
                        perSlotLevel: $0.perSlotLevel?.evaluate(context: context),
                    )
                },
                isAvailable: costs.allSatisfy { cost in
                    resources[cost.resource].map { $0.maximum - $0.used >= cost.amount } ?? false
                },
            )
        }
    }

    private func toHit(attack: Action.Attack, context: FormulaContext) -> Sheet.Value {
        switch attack.kind {
        case .spell:
            var value = Sheet.Value("Spellcasting", context.spellModifier)
            value.add("Proficiency", proficiencyBonus)
            return modified(value, stat: .spellAttack)
        case .weapon:
            var value = switch attack.range {
            case .melee: abilityValue(.str)
            case .ranged: abilityValue(.dex)
            }
            value.add("Proficiency", proficiencyBonus)
            return modified(value, stat: .weaponAttack(attack.range))
        }
    }

    // MARK: - Inventory

    private mutating func inventory() -> [Sheet.Item] {
        if character.inventory.count(where: { $0.isAttuned }) > 3 {
            warnings.append("You can only attune to 3 items")
        }
        return character.inventory.map { item in
            let entry = content.entries[item.item]
            if entry == nil {
                warnings.append("Your inventory has missing content: \(item.item.string)")
            }
            let details = entry?.details.item
            return Sheet.Item(
                id: item.id,
                entry: item.item,
                name: entry?.name ?? item.item.string,
                text: entry?.text ?? "",
                kind: entry?.details.kind,
                quantity: item.quantity,
                weight: Double(item.quantity) * (details?.weight ?? 0),
                isEquipped: item.isEquipped,
                requiresAttunement: details?.requiresAttunement ?? false,
                isAttuned: item.isAttuned,
            )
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
