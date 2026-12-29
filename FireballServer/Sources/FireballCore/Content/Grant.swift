import Foundation

/// Something an entry gives a character. An item's grants apply while it's
/// equipped, and attuned if it needs that.
struct LeveledGrant: Codable, Equatable, Sendable {
    /// The level this starts at: in the class the entry came from, or the
    /// character's level if it didn't come from one. Nil means always.
    var level: Int?
    /// Whether `level` is always the character's.
    var usesCharacterLevel: Bool
    /// For a class's grants, whether it's the character's first class. Nil
    /// means either.
    var classUse: ClassUse?
    /// All of these have to be true. Only for what `Grant.situationalUse` isn't
    /// nil for.
    var conditions: [Condition]
    /// Whether it only applies sometimes, as the entry's text explains, such as
    /// for saves against being Frightened. `Grant.situationalUse` says what the
    /// sheet does about it.
    var isSituational: Bool
    var grant: Grant

    enum ClassUse: String, Codable, Sendable {
        case first
        case additional
    }

    private enum CodingKeys: String, CodingKey {
        case level
        case usesCharacterLevel
        case classUse
        case conditions
        case isSituational
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        level = try container.decodeIfPresent(Int.self, forKey: .level)
        usesCharacterLevel = try container.decodeFlag(.usesCharacterLevel)
        classUse = try container.decodeIfPresent(ClassUse.self, forKey: .classUse)
        conditions = try container.decodeList(.conditions)
        isSituational = try container.decodeFlag(.isSituational)
        grant = try Grant(from: decoder)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(level, forKey: .level)
        if usesCharacterLevel { try container.encode(true, forKey: .usesCharacterLevel) }
        try container.encodeIfPresent(classUse, forKey: .classUse)
        if !conditions.isEmpty { try container.encode(conditions, forKey: .conditions) }
        if isSituational { try container.encode(true, forKey: .isSituational) }
        try grant.encode(to: encoder)
    }
}

/// Written as an object with a `type`, alongside the value's own fields.
enum Grant: Codable, Equatable, Sendable {
    case modifier(Modifier)
    case abilityIncrease(AbilityIncrease)
    case spellList(SpellList)
    case proficiency(Proficiency)
    case expertise(Proficiency)
    case resistance(DamageType)
    case immunity(DamageType)
    case conditionImmunity(StatusCondition)
    case rollMode(RollModeGrant)
    case rollBonus(RollBonus)
    case rollMinimum(RollMinimum)
    case hitDamage(HitDamage)
    case spellBonus(SpellBonus)
    case unarmedStrike(UnarmedStrike)
    case weaponAbility(WeaponAbility)
    case resource(Resource)
    case action(Action)
    case effect(Effect)
    /// A spell that can be cast without a spell slot. To always have a spell
    /// prepared, grant its entry.
    case spell(SpellGrant)
    case infusion(Infusion)
    case entry(EntryID)
    case choice(Choice)
    /// A rule for the player to remember, in a sentence. The sheet shows it with
    /// whatever else the entry gives.
    case prose(String)

    private enum Kind: String, Codable {
        case modifier
        case abilityIncrease
        case spellList
        case proficiency
        case expertise
        case resistance
        case immunity
        case conditionImmunity
        case rollMode
        case rollBonus
        case rollMinimum
        case hitDamage
        case spellBonus
        case unarmedStrike
        case weaponAbility
        case resource
        case action
        case effect
        case spell
        case infusion
        case entry
        case choice
        case prose
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case proficiency
        case damageType
        case condition
        case entry
        case text
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Choices' options have grants too, which could otherwise overflow the
        // stack.
        guard decoder.codingPath.count < 40 else {
            throw DecodingError.dataCorrupted(DecodingError.Context(
                codingPath: decoder.codingPath,
                debugDescription: "too many nested choices",
            ))
        }
        let type = try container.decode(String.self, forKey: .type)
        guard let kind = Kind(rawValue: type) else {
            throw DecodingError.dataCorruptedError(
                forKey: .type,
                in: container,
                debugDescription: "unknown type '\(type)'. It might need a newer version of Fireball",
            )
        }
        switch kind {
        case .modifier:
            self = .modifier(try Modifier(from: decoder))
        case .abilityIncrease:
            self = .abilityIncrease(try AbilityIncrease(from: decoder))
        case .spellList:
            self = .spellList(try SpellList(from: decoder))
        case .proficiency:
            self = .proficiency(try container.decode(Proficiency.self, forKey: .proficiency))
        case .expertise:
            self = .expertise(try container.decode(Proficiency.self, forKey: .proficiency))
        case .resistance:
            self = .resistance(try container.decode(DamageType.self, forKey: .damageType))
        case .immunity:
            self = .immunity(try container.decode(DamageType.self, forKey: .damageType))
        case .conditionImmunity:
            self = .conditionImmunity(
                try container.decode(StatusCondition.self, forKey: .condition),
            )
        case .rollMode:
            self = .rollMode(try RollModeGrant(from: decoder))
        case .rollBonus:
            self = .rollBonus(try RollBonus(from: decoder))
        case .rollMinimum:
            self = .rollMinimum(try RollMinimum(from: decoder))
        case .spellBonus:
            self = .spellBonus(try SpellBonus(from: decoder))
        case .hitDamage:
            self = .hitDamage(try HitDamage(from: decoder))
        case .unarmedStrike:
            self = .unarmedStrike(try UnarmedStrike(from: decoder))
        case .weaponAbility:
            self = .weaponAbility(try WeaponAbility(from: decoder))
        case .effect:
            self = .effect(try Effect(from: decoder))
        case .spell:
            self = .spell(try SpellGrant(from: decoder))
        case .resource:
            self = .resource(try Resource(from: decoder))
        case .action:
            self = .action(try Action(from: decoder))
        case .infusion:
            self = .infusion(try Infusion(from: decoder))
        case .entry:
            self = .entry(try container.decode(EntryID.self, forKey: .entry))
        case .choice:
            self = .choice(try Choice(from: decoder))
        case .prose:
            self = .prose(try container.decode(String.self, forKey: .text))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .modifier(let modifier):
            try container.encode(Kind.modifier, forKey: .type)
            try modifier.encode(to: encoder)
        case .abilityIncrease(let increase):
            try container.encode(Kind.abilityIncrease, forKey: .type)
            try increase.encode(to: encoder)
        case .spellList(let list):
            try container.encode(Kind.spellList, forKey: .type)
            try list.encode(to: encoder)
        case .proficiency(let proficiency):
            try container.encode(Kind.proficiency, forKey: .type)
            try container.encode(proficiency, forKey: .proficiency)
        case .expertise(let proficiency):
            try container.encode(Kind.expertise, forKey: .type)
            try container.encode(proficiency, forKey: .proficiency)
        case .resistance(let damageType):
            try container.encode(Kind.resistance, forKey: .type)
            try container.encode(damageType, forKey: .damageType)
        case .immunity(let damageType):
            try container.encode(Kind.immunity, forKey: .type)
            try container.encode(damageType, forKey: .damageType)
        case .conditionImmunity(let condition):
            try container.encode(Kind.conditionImmunity, forKey: .type)
            try container.encode(condition, forKey: .condition)
        case .rollMode(let rollMode):
            try container.encode(Kind.rollMode, forKey: .type)
            try rollMode.encode(to: encoder)
        case .rollBonus(let bonus):
            try container.encode(Kind.rollBonus, forKey: .type)
            try bonus.encode(to: encoder)
        case .rollMinimum(let minimum):
            try container.encode(Kind.rollMinimum, forKey: .type)
            try minimum.encode(to: encoder)
        case .spellBonus(let bonus):
            try container.encode(Kind.spellBonus, forKey: .type)
            try bonus.encode(to: encoder)
        case .hitDamage(let damage):
            try container.encode(Kind.hitDamage, forKey: .type)
            try damage.encode(to: encoder)
        case .unarmedStrike(let strike):
            try container.encode(Kind.unarmedStrike, forKey: .type)
            try strike.encode(to: encoder)
        case .weaponAbility(let weapon):
            try container.encode(Kind.weaponAbility, forKey: .type)
            try weapon.encode(to: encoder)
        case .effect(let effect):
            try container.encode(Kind.effect, forKey: .type)
            try effect.encode(to: encoder)
        case .spell(let spell):
            try container.encode(Kind.spell, forKey: .type)
            try spell.encode(to: encoder)
        case .resource(let resource):
            try container.encode(Kind.resource, forKey: .type)
            try resource.encode(to: encoder)
        case .action(let action):
            try container.encode(Kind.action, forKey: .type)
            try action.encode(to: encoder)
        case .infusion(let infusion):
            try container.encode(Kind.infusion, forKey: .type)
            try infusion.encode(to: encoder)
        case .entry(let entry):
            try container.encode(Kind.entry, forKey: .type)
            try container.encode(entry, forKey: .entry)
        case .choice(let choice):
            try container.encode(Kind.choice, forKey: .type)
            try choice.encode(to: encoder)
        case .prose(let text):
            try container.encode(Kind.prose, forKey: .type)
            try container.encode(text, forKey: .text)
        }
    }
}

// MARK: -

extension Grant {
    /// What the sheet does with a grant that only applies sometimes, since only
    /// the player can tell when.
    enum SituationalUse {
        /// Names its source with the roll, for the player to apply.
        case shown
        /// Makes it an effect that the player turns on and off, since the grant
        /// changes numbers that are always there.
        case toggled
    }

    /// Nil if the grant can't depend on anything but the level.
    var situationalUse: SituationalUse? {
        switch self {
        case .rollMode, .rollBonus, .rollMinimum, .hitDamage, .spellBonus: .shown
        case .modifier, .proficiency, .expertise, .resistance, .immunity, .conditionImmunity,
             .unarmedStrike, .weaponAbility:
            .toggled
        case .abilityIncrease, .spellList, .resource, .action, .effect, .spell, .infusion, .entry,
             .choice, .prose:
            nil
        }
    }
}

extension LeveledGrant {
    /// Whether it's only on when the player says so.
    var isToggled: Bool { isSituational && grant.situationalUse == .toggled }
}

// MARK: - Modifiers and resources

struct Modifier: Codable, Equatable, Sendable {
    enum Operation: String, Codable, Sendable {
        case add
        /// Raises the stat to the amount, if it's lower.
        case atLeast
        /// Replaces the total, whatever else changes it. The highest wins.
        case set
    }

    var stat: Stat
    var operation: Operation
    var amount: Formula
    /// Adding stops at this total, such as 25 for an ability score.
    var maximum: Int?
    /// For spell attacks and save DCs, the classes whose spells it's for. Empty
    /// for all spells.
    var spellClasses: [EntryID]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        stat = try container.decode(Stat.self, forKey: .stat)
        operation = try container.decode(Operation.self, forKey: .operation)
        amount = try container.decode(Formula.self, forKey: .amount)
        maximum = try container.decodeIfPresent(Int.self, forKey: .maximum)
        spellClasses = try container.decodeList(.spellClasses)
    }
}

/// A race's ability score increase. The player can move it to another ability,
/// as long as each increase goes to a different one. Answered like a choice.
struct AbilityIncrease: Codable, Equatable, Sendable {
    let id: PartID
    var amount: Int
    /// Where it usually goes. Nil if the player always picks.
    var ability: Ability?
}

/// Magic that the character can put in an item, for them or anyone else to use.
/// It's in one item at a time, and `Stat.infusedItems` limits how many are.
struct Infusion: Codable, Equatable, Sendable {
    /// What the item becomes: a variant of it, or something made for this. The
    /// player picks one each time.
    var items: [EntryID]
}

/// Adds spells to a class's list for this character, as a Warlock's patron
/// does. Choices offer them as if they had the tag.
struct SpellList: Codable, Equatable, Sendable {
    /// Such as `warlock-spell`.
    var tag: String
    var spells: [EntryID]
}

struct RollModeGrant: Codable, Equatable, Sendable {
    enum Mode: String, Codable, Sendable {
        case advantage
        case disadvantage
    }

    var on: D20Test
    var mode: Mode
    /// For attack rolls, only those that use this ability.
    var ability: Ability?
}

/// Dice to add to a d20 roll, such as 1d4 from Bless. Fixed amounts are
/// modifiers instead.
struct RollBonus: Codable, Equatable, Sendable {
    var on: D20Test
    var amount: Formula
}

/// Counts a low d20 as a higher one, as Reliable Talent does.
struct RollMinimum: Codable, Equatable, Sendable {
    var on: D20Test
    var minimum: Int
    /// Only for rolls that add the character's proficiency bonus.
    var needsProficiency: Bool

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        on = try container.decode(D20Test.self, forKey: .on)
        minimum = try container.decode(Int.self, forKey: .minimum)
        needsProficiency = try container.decodeFlag(.needsProficiency)
    }
}

/// Improves some of the character's spells, as Agonizing Blast does.
struct SpellBonus: Codable, Equatable, Sendable {
    /// Empty for any.
    var spells: [EntryID]
    var schools: [Spell.School]
    /// Only for damage of these types. Empty for any.
    var damageTypes: [DamageType]
    var isCantripOnly: Bool
    /// Only for spells from the class that gives this.
    var isClassOnly: Bool
    /// Added to each damage roll, or if the grant is situational, rolled
    /// separately.
    var damage: Formula?
    /// Replaces the spell's own.
    var range: String?

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        spells = try container.decodeList(.spells)
        schools = try container.decodeList(.schools)
        damageTypes = try container.decodeList(.damageTypes)
        isCantripOnly = try container.decodeFlag(.isCantripOnly)
        isClassOnly = try container.decodeFlag(.isClassOnly)
        damage = try container.decodeIfPresent(Formula.self, forKey: .damage)
        range = try container.decodeIfPresent(String.self, forKey: .range)
    }
}

/// More damage when an attack hits. If a weapon grants it, it's only for that
/// weapon.
struct HitDamage: Codable, Equatable, Sendable {
    enum Attack: String, Codable, Sendable {
        /// With a melee weapon, even if it's thrown.
        case melee
        case ranged
        case unarmed
    }

    var amount: Formula
    /// Nil for the weapon's own type.
    var damageType: DamageType?
    /// Which attacks it's for. At least one.
    var attacks: [Attack]
    /// Only for attacks that use this ability.
    var ability: Ability?

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        amount = try container.decode(Formula.self, forKey: .amount)
        damageType = try container.decodeIfPresent(DamageType.self, forKey: .damageType)
        attacks = try container.decodeList(.attacks)
        ability = try container.decodeIfPresent(Ability.self, forKey: .ability)
    }
}

/// Better Unarmed Strikes.
struct UnarmedStrike: Codable, Equatable, Sendable {
    /// Replaces the usual 1, before the ability modifier.
    var damage: Formula
    /// Can be used instead of Strength.
    var abilities: [Ability]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        damage = try container.decode(Formula.self, forKey: .damage)
        abilities = try container.decodeList(.abilities)
    }
}

/// Better attacks with some weapons, such as a Monk's.
struct WeaponAbility: Codable, Equatable, Sendable {
    /// Matches weapons that have all of what's set.
    struct Pattern: Codable, Equatable, Sendable {
        var category: WeaponCategory?
        var range: AttackRange?
        var property: Weapon.Property?
        /// None of these.
        var excludedProperties: [Weapon.Property]
        /// Such as `Shortsword`, which magic versions of it match too.
        var name: String?

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            category = try container.decodeIfPresent(WeaponCategory.self, forKey: .category)
            range = try container.decodeIfPresent(AttackRange.self, forKey: .range)
            property = try container.decodeIfPresent(Weapon.Property.self, forKey: .property)
            excludedProperties = try container.decodeList(.excludedProperties)
            name = try container.decodeIfPresent(String.self, forKey: .name)
        }

        func matches(_ weapon: Weapon, name weaponName: String) -> Bool {
            (category == nil || weapon.category == category)
                && (range == nil || weapon.range == range)
                && property.map { weapon.properties.contains($0) } != false
                && !excludedProperties.contains { weapon.properties.contains($0) }
                && (name == nil || name == weaponName)
        }
    }

    /// Any of these. Empty for all weapons.
    var weapons: [Pattern]
    /// Can be used instead of the weapon's usual ability.
    var abilities: [Ability]
    /// Can be rolled instead of the weapon's own damage.
    var damage: Formula?

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        weapons = try container.decodeList(.weapons)
        abilities = try container.decodeList(.abilities)
        damage = try container.decodeIfPresent(Formula.self, forKey: .damage)
    }
}

/// Something that's on for a while, such as Rage. Its grants apply while it is.
struct Effect: Codable, Equatable, Sendable {
    let id: PartID
    var name: String
    var grants: [LeveledGrant]
    /// Whether it's for someone else, such as a target of Bane. The sheet leaves
    /// it out unless the player says it's on them.
    var isForOthers: Bool
    /// Whether it lasts through a long rest, as a curse does.
    var outlastsRest: Bool

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(PartID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        grants = try container.decodeList(.grants)
        isForOthers = try container.decodeFlag(.isForOthers)
        outlastsRest = try container.decodeFlag(.outlastsRest)
    }
}

struct SpellGrant: Codable, Equatable, Sendable {
    let id: PartID
    var spell: EntryID
    /// Nil for the ability this entry's spells usually use.
    var ability: Ability?
    /// The level it's cast at. Nil for the spell's own.
    var castingLevel: Formula?
    /// Replaces the spell save DC, for items with their own.
    var dc: Formula?
    var attackBonus: Formula?
    var costs: [Action.Cost]
    /// Also spends a slot, and casts it at that level.
    var spellSlot: SlotCost?

    init(id: PartID, spell: EntryID, costs: [Action.Cost]) {
        self.id = id
        self.spell = spell
        self.costs = costs
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(PartID.self, forKey: .id)
        spell = try container.decode(EntryID.self, forKey: .spell)
        ability = try container.decodeIfPresent(Ability.self, forKey: .ability)
        castingLevel = try container.decodeIfPresent(Formula.self, forKey: .castingLevel)
        dc = try container.decodeIfPresent(Formula.self, forKey: .dc)
        attackBonus = try container.decodeIfPresent(Formula.self, forKey: .attackBonus)
        costs = try container.decodeList(.costs)
        spellSlot = try container.decodeIfPresent(SlotCost.self, forKey: .spellSlot)
    }
}

/// A spell slot that the player picks to spend.
struct SlotCost: Codable, Equatable, Sendable {
    /// Each level above it counts as an extra use for `perExtra`.
    var minimumLevel: Int
    /// Levels above this don't add anything. Nil for no limit.
    var maximumCounted: Int?
    /// Only the slots from Pact Magic.
    var isPactOnly: Bool

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        minimumLevel = try container.decodeIfPresent(Int.self, forKey: .minimumLevel) ?? 1
        maximumCounted = try container.decodeIfPresent(Int.self, forKey: .maximumCounted)
        isPactOnly = try container.decodeFlag(.isPactOnly)
    }
}

/// A pool of uses that actions spend and rests restore.
struct Resource: Codable, Equatable, Sendable {
    struct Recovery: Codable, Equatable, Sendable {
        enum Trigger: String, Codable, Sendable {
            case shortRest
            case longRest
            case dawn
            case initiative
        }

        var on: Trigger
        /// Nil restores all uses. Can have dice.
        var amount: Formula?
        /// When a feature starts to recover this way, as for grants.
        var level: Int?
    }

    /// Uses that several features share, such as Superiority Dice. Whatever
    /// spends one of the resources in a pool can spend any of them.
    struct Pool: Codable, Equatable, Sendable {
        enum Combining: String, Codable, Sendable {
            case sum
            /// Only the largest maximum counts, as for Channel Divinity.
            case highest
        }

        /// The same in every resource that shares it, such as
        /// `superiority-dice`.
        var key: PartID
        var combining: Combining
    }

    let id: PartID
    var name: String
    /// 99 means unlimited.
    var maximum: Formula
    var recovery: [Recovery]
    var pool: Pool?
}

// MARK: - Actions

/// Something to do from the sheet. Attacks with weapons don't need one; they
/// come from the weapon's own fields.
struct Action: Codable, Equatable, Sendable {
    /// In the order that the sheet lists them.
    enum Activation: String, CaseIterable, Codable, Sendable {
        case action
        case bonusAction
        case reaction
        case free
        case minutes
    }

    struct Cost: Codable, Equatable, Sendable {
        var resource: PartReference
        var amount: Formula
        /// For actions where the player decides how much to spend.
        var maximumAmount: Formula?
    }

    struct Attack: Codable, Equatable, Sendable {
        enum Kind: String, Codable, Sendable {
            case weapon
            case spell
            /// With the bonus of the character's Unarmed Strikes.
            case unarmed
        }

        var kind: Kind
        /// Doesn't matter for an unarmed attack, which is always melee.
        var range: AttackRange
        /// For a weapon attack that can use this instead of Strength or Dexterity.
        var ability: Ability?
        /// Replaces the character's own bonus, for items with a fixed one.
        var bonus: Formula?
        /// How many attacks to make, such as Eldritch Blast's beams. Nil for 1.
        var count: Formula?
    }

    struct Save: Codable, Equatable, Sendable {
        var ability: Ability
        var dc: Formula
        /// Whether a success halves the damage, rather than avoiding it.
        var isHalfOnSuccess: Bool

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            ability = try container.decode(Ability.self, forKey: .ability)
            dc = try container.decode(Formula.self, forKey: .dc)
            isHalfOnSuccess = try container.decodeFlag(.isHalfOnSuccess)
        }
    }

    struct Damage: Codable, Equatable, Sendable {
        var amount: Formula
        /// Nil if it's one of several, as for Chromatic Orb.
        var type: DamageType?
        /// Added for each spell slot level above the lowest it can use, or use
        /// spent above the first.
        var perExtra: Formula?
    }

    struct Healing: Codable, Equatable, Sendable {
        var amount: Formula
        var perExtra: Formula?
        /// Gives temporary hit points instead.
        var isTemporary: Bool

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            amount = try container.decode(Formula.self, forKey: .amount)
            perExtra = try container.decodeIfPresent(Formula.self, forKey: .perExtra)
            isTemporary = try container.decodeFlag(.isTemporary)
        }
    }

    /// Uses of a resource to get back, up to its maximum.
    struct Gain: Codable, Equatable, Sendable {
        var resource: PartReference
        var amount: Formula
        /// As for `Damage`.
        var perExtra: Formula?
    }

    /// Spell slots to get back, which the player picks.
    struct SlotGain: Codable, Equatable, Sendable {
        /// The highest level a slot can have.
        var maximumLevel: Formula
        /// What the slots' levels can add up to. Nil for one slot.
        var totalLevels: Formula?
        var isPactOnly: Bool

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            maximumLevel = try container.decode(Formula.self, forKey: .maximumLevel)
            totalLevels = try container.decodeIfPresent(Formula.self, forKey: .totalLevels)
            isPactOnly = try container.decodeFlag(.isPactOnly)
        }
    }

    let id: PartID
    var name: String
    var activation: Activation
    var costs: [Cost]
    var spellSlot: SlotCost?
    var attack: Attack?
    var save: Save?
    var damage: [Damage]
    var healing: Healing?
    /// Any other dice, such as a Bardic Inspiration die.
    var roll: Formula?
    /// The effect this turns on.
    var effect: PartReference?
    /// Uses up one of the item. The character only has to carry it.
    var consumesItem: Bool
    var regains: [Gain]
    var regainsSlots: SlotGain?

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(PartID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        activation = try container.decode(Activation.self, forKey: .activation)
        costs = try container.decodeList(.costs)
        attack = try container.decodeIfPresent(Attack.self, forKey: .attack)
        save = try container.decodeIfPresent(Save.self, forKey: .save)
        damage = try container.decodeList(.damage)
        healing = try container.decodeIfPresent(Healing.self, forKey: .healing)
        roll = try container.decodeIfPresent(Formula.self, forKey: .roll)
        effect = try container.decodeIfPresent(PartReference.self, forKey: .effect)
        consumesItem = try container.decodeFlag(.consumesItem)
        spellSlot = try container.decodeIfPresent(SlotCost.self, forKey: .spellSlot)
        regains = try container.decodeList(.regains)
        regainsSlots = try container.decodeIfPresent(SlotGain.self, forKey: .regainsSlots)
    }
}

// MARK: - Choices

/// A decision the player makes. The answer is `count` strings, whatever the
/// choice is from.
struct Choice: Codable, Equatable, Sendable {
    let id: PartID
    var name: String
    var count: Formula
    var from: ChoiceSource
    /// Whether the player can pick fewer. Hidden while there's nothing to pick.
    var isOptional: Bool

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(PartID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        count = try container.decode(Formula.self, forKey: .count)
        from = try container.decode(ChoiceSource.self, forKey: .from)
        isOptional = try container.decodeFlag(.isOptional)
    }
}

enum ChoiceSource: Codable, Equatable, Sendable {
    /// Grants the chosen entries. Answered with entry IDs.
    case entries(EntryFilter)
    /// Answered with proficiencies.
    case proficiencies([Proficiency])
    /// Expertise in proficiencies the character has. Answered with them.
    case expertise([Proficiency])
    /// The ability for spells this entry grants. Answered with an ability.
    case spellcastingAbility([Ability])
    /// Adds 1 per pick, so an ability can repeat. Answered with abilities.
    case abilityScores(AbilityScores)
    /// Answered with option IDs.
    case options([Option])

    /// Entries from any pack that match, so homebrew can join existing lists.
    struct EntryFilter: Codable, Equatable, Sendable {
        var kind: Details.Kind
        /// Any of these. Empty for all entries.
        var tags: [String]
        /// For spells.
        var minimumSpellLevel: Formula?
        var maximumSpellLevel: Formula?
        /// For spells. Empty for all of them.
        var schools: [Spell.School]
        /// For spells, lets the character cast the picked ones for this
        /// instead of a spell slot. Free if empty.
        var castingCosts: [Action.Cost]?
        /// The level that `castingCosts` casts them at, if it's higher than the
        /// spell's own.
        var castingLevel: Formula?
        /// Only what's picked for these other choices in the same entry, as
        /// for preparing spells from a spellbook. Empty for no limit.
        var pickedFor: [PartID]
        /// For spells, only allows casting the picked ones as Rituals, as from
        /// a spellbook.
        var isRitualOnly: Bool

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            kind = try container.decode(Details.Kind.self, forKey: .kind)
            tags = try container.decodeList(.tags)
            minimumSpellLevel = try container.decodeIfPresent(
                Formula.self,
                forKey: .minimumSpellLevel,
            )
            maximumSpellLevel = try container.decodeIfPresent(
                Formula.self,
                forKey: .maximumSpellLevel,
            )
            schools = try container.decodeList(.schools)
            castingCosts = try container.decodeIfPresent([Action.Cost].self, forKey: .castingCosts)
            castingLevel = try container.decodeIfPresent(Formula.self, forKey: .castingLevel)
            pickedFor = try container.decodeList(.pickedFor)
            isRitualOnly = try container.decodeFlag(.isRitualOnly)
        }

        /// Doesn't check what depends on the character: spell levels, a
        /// subclass's class, a subrace's race, and other choices. `extraTags`
        /// are those that only this character's entry has.
        func matches(_ entry: Entry, extraTags: [String] = []) -> Bool {
            guard entry.details.kind == kind else { return false }
            if
                case .spell(let spell) = entry.details,
                !schools.isEmpty,
                !schools.contains(spell.school) { return false }
            return tags.isEmpty
                || tags.contains { entry.tags.contains($0) || extraTags.contains($0) }
        }
    }

    struct AbilityScores: Codable, Equatable, Sendable {
        var abilities: [Ability]
        var maximumEach: Int
        /// Increases stop at this score, usually 20.
        var maximumScore: Int
    }

    struct Option: Codable, Equatable, Sendable {
        let id: PartID
        var name: String
        var grants: [LeveledGrant]
    }

    /// Whether any answer can raise ability scores.
    var affectsAbilityScores: Bool {
        switch self {
        case .abilityScores: true
        case .options(let options):
            options.flatMap { Entry.allGrants($0.grants) }.contains { grant in
                switch grant {
                case .abilityIncrease: true
                case .choice(let choice): choice.from.affectsAbilityScores
                default: false
                }
            }
        case .entries, .proficiencies, .expertise, .spellcastingAbility: false
        }
    }

    private enum Kind: String, Codable {
        case entries
        case proficiencies
        case expertise
        case spellcastingAbility
        case abilityScores
        case options
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case proficiencies
        case abilities
        case options
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .type) {
        case .entries:
            self = .entries(try EntryFilter(from: decoder))
        case .proficiencies:
            self = .proficiencies(
                try container.decode([Proficiency].self, forKey: .proficiencies),
            )
        case .expertise:
            self = .expertise(try container.decode([Proficiency].self, forKey: .proficiencies))
        case .spellcastingAbility:
            self = .spellcastingAbility(try container.decode([Ability].self, forKey: .abilities))
        case .abilityScores:
            self = .abilityScores(try AbilityScores(from: decoder))
        case .options:
            self = .options(try container.decode([Option].self, forKey: .options))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .entries(let filter):
            try container.encode(Kind.entries, forKey: .type)
            try filter.encode(to: encoder)
        case .proficiencies(let proficiencies):
            try container.encode(Kind.proficiencies, forKey: .type)
            try container.encode(proficiencies, forKey: .proficiencies)
        case .expertise(let proficiencies):
            try container.encode(Kind.expertise, forKey: .type)
            try container.encode(proficiencies, forKey: .proficiencies)
        case .spellcastingAbility(let abilities):
            try container.encode(Kind.spellcastingAbility, forKey: .type)
            try container.encode(abilities, forKey: .abilities)
        case .abilityScores(let scores):
            try container.encode(Kind.abilityScores, forKey: .type)
            try scores.encode(to: encoder)
        case .options(let options):
            try container.encode(Kind.options, forKey: .type)
            try container.encode(options, forKey: .options)
        }
    }
}
