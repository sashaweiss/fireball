import Foundation

/// Something an entry gives a character. An item's grants apply while it's
/// equipped, and attuned if it needs that.
struct LeveledGrant: Codable, Equatable, Sendable {
    /// The level this starts at: in the class the entry came from, or the
    /// character's level if it didn't come from one. Nil means always.
    var level: Int?
    var grant: Grant

    private enum CodingKeys: String, CodingKey {
        case level
    }

    init(from decoder: Decoder) throws {
        level = try decoder.container(keyedBy: CodingKeys.self)
            .decodeIfPresent(Int.self, forKey: .level)
        grant = try Grant(from: decoder)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(level, forKey: .level)
        try grant.encode(to: encoder)
    }
}

/// Written as an object with a `type`, alongside the value's own fields.
enum Grant: Codable, Equatable, Sendable {
    case modifier(Modifier)
    case proficiency(Proficiency)
    case expertise(Proficiency)
    case resistance(DamageType)
    case resource(Resource)
    case action(Action)
    case entry(EntryID)
    case choice(Choice)

    private enum Kind: String, Codable {
        case modifier
        case proficiency
        case expertise
        case resistance
        case resource
        case action
        case entry
        case choice
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case proficiency
        case damageType
        case entry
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
        switch try container.decode(Kind.self, forKey: .type) {
        case .modifier:
            self = .modifier(try Modifier(from: decoder))
        case .proficiency:
            self = .proficiency(try container.decode(Proficiency.self, forKey: .proficiency))
        case .expertise:
            self = .expertise(try container.decode(Proficiency.self, forKey: .proficiency))
        case .resistance:
            self = .resistance(try container.decode(DamageType.self, forKey: .damageType))
        case .resource:
            self = .resource(try Resource(from: decoder))
        case .action:
            self = .action(try Action(from: decoder))
        case .entry:
            self = .entry(try container.decode(EntryID.self, forKey: .entry))
        case .choice:
            self = .choice(try Choice(from: decoder))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .modifier(let modifier):
            try container.encode(Kind.modifier, forKey: .type)
            try modifier.encode(to: encoder)
        case .proficiency(let proficiency):
            try container.encode(Kind.proficiency, forKey: .type)
            try container.encode(proficiency, forKey: .proficiency)
        case .expertise(let proficiency):
            try container.encode(Kind.expertise, forKey: .type)
            try container.encode(proficiency, forKey: .proficiency)
        case .resistance(let damageType):
            try container.encode(Kind.resistance, forKey: .type)
            try container.encode(damageType, forKey: .damageType)
        case .resource(let resource):
            try container.encode(Kind.resource, forKey: .type)
            try resource.encode(to: encoder)
        case .action(let action):
            try container.encode(Kind.action, forKey: .type)
            try action.encode(to: encoder)
        case .entry(let entry):
            try container.encode(Kind.entry, forKey: .type)
            try container.encode(entry, forKey: .entry)
        case .choice(let choice):
            try container.encode(Kind.choice, forKey: .type)
            try choice.encode(to: encoder)
        }
    }
}

// MARK: - Modifiers and resources

struct Modifier: Codable, Equatable, Sendable {
    enum Operation: String, Codable, Sendable {
        case add
        /// Raises the stat to the amount, if it's lower.
        case atLeast
    }

    var stat: Stat
    var operation: Operation
    var amount: Formula
    /// Adding stops at this total, such as 25 for an ability score.
    var maximum: Int?
    var condition: Condition?
}

/// A pool of uses that actions spend and rests restore.
struct Resource: Codable, Equatable, Sendable {
    struct Recovery: Codable, Equatable, Sendable {
        enum Trigger: String, Codable, Sendable {
            case shortRest
            case longRest
            case dawn
        }

        var on: Trigger
        /// Nil restores all uses. Can have dice.
        var amount: Formula?
    }

    let id: PartID
    var name: String
    var maximum: Formula
    var recovery: [Recovery]
}

// MARK: - Actions

/// Something to do from the sheet. Attacks with weapons don't need one; they
/// come from the weapon's own fields.
struct Action: Codable, Equatable, Sendable {
    enum Activation: String, Codable, Sendable {
        case action
        case bonusAction
        case reaction
        case free
        case minutes
    }

    struct Cost: Codable, Equatable, Sendable {
        var resource: PartReference
        var amount: Formula
    }

    struct Attack: Codable, Equatable, Sendable {
        enum Kind: String, Codable, Sendable {
            case weapon
            case spell
        }

        var kind: Kind
        var range: AttackRange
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
        var type: DamageType
        /// Added for each spell slot level above the spell's own.
        var perSlotLevel: Formula?
    }

    struct Healing: Codable, Equatable, Sendable {
        var amount: Formula
        var perSlotLevel: Formula?
    }

    let id: PartID
    var name: String
    var activation: Activation
    var costs: [Cost]
    var attack: Attack?
    var save: Save?
    var damage: [Damage]
    var healing: Healing?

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
}

enum ChoiceSource: Codable, Equatable, Sendable {
    /// Grants the chosen entries. Answered with entry IDs.
    case entries(EntryFilter)
    /// Answered with proficiencies.
    case proficiencies([Proficiency])
    /// Adds 1 per pick, so an ability can repeat. Answered with abilities.
    case abilityScores(AbilityScores)
    /// Allows using the chosen weapons' masteries. Answered with entry IDs.
    case weaponMasteries(WeaponFilter)
    /// Answered with option IDs.
    case options([Option])

    /// Entries from any pack that match, so homebrew can join existing lists.
    struct EntryFilter: Codable, Equatable, Sendable {
        var kind: Details.Kind
        var tag: String?

        func matches(_ entry: Entry) -> Bool {
            entry.details.kind == kind && (tag == nil || entry.tags.contains { $0 == tag })
        }
    }

    struct AbilityScores: Codable, Equatable, Sendable {
        var abilities: [Ability]
        var maximumEach: Int
        /// Increases stop at this score: 20, except for Epic Boons.
        var maximumScore: Int
    }

    struct WeaponFilter: Codable, Equatable, Sendable {
        var categories: [WeaponCategory]
        /// Nil allows both.
        var range: AttackRange?

        func matches(_ weapon: Weapon) -> Bool {
            weapon.mastery != nil && categories.contains(weapon.category)
                && (range == nil || weapon.range == range)
        }
    }

    struct Option: Codable, Equatable, Sendable {
        let id: PartID
        var name: String
        var grants: [LeveledGrant]
    }

    private enum Kind: String, Codable {
        case entries
        case proficiencies
        case abilityScores
        case weaponMasteries
        case options
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case proficiencies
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
        case .abilityScores:
            self = .abilityScores(try AbilityScores(from: decoder))
        case .weaponMasteries:
            self = .weaponMasteries(try WeaponFilter(from: decoder))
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
        case .abilityScores(let scores):
            try container.encode(Kind.abilityScores, forKey: .type)
            try scores.encode(to: encoder)
        case .weaponMasteries(let filter):
            try container.encode(Kind.weaponMasteries, forKey: .type)
            try filter.encode(to: encoder)
        case .options(let options):
            try container.encode(Kind.options, forKey: .type)
            try container.encode(options, forKey: .options)
        }
    }
}
