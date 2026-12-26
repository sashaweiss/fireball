import Foundation

/// What an entry is, with the fields specific to that kind. Written as an
/// object with a `kind`, alongside the value's own fields.
enum Details: Codable, Equatable, Sendable {
    case characterClass(CharacterClass)
    case subclass(Subclass)
    case species(Species)
    case background
    case feat(Feat)
    case feature
    case weapon(Weapon)
    case armor(Armor)
    case gear(Item)
    case spell(Spell)
    case rule

    enum Kind: String, Codable, CaseIterable, Sendable {
        case characterClass = "class"
        case subclass
        case species
        case background
        case feat
        case feature
        case weapon
        case armor
        case gear
        case spell
        case rule
    }

    var kind: Kind {
        switch self {
        case .characterClass: .characterClass
        case .subclass: .subclass
        case .species: .species
        case .background: .background
        case .feat: .feat
        case .feature: .feature
        case .weapon: .weapon
        case .armor: .armor
        case .gear: .gear
        case .spell: .spell
        case .rule: .rule
        }
    }

    /// The fields all items have, if this is one.
    var item: Item? {
        switch self {
        case .weapon(let weapon): weapon.item
        case .armor(let armor): armor.item
        case .gear(let item): item
        case .characterClass, .subclass, .species, .background, .feat, .feature, .spell, .rule: nil
        }
    }

    private enum CodingKeys: String, CodingKey {
        case kind
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .kind) {
        case .characterClass: self = .characterClass(try CharacterClass(from: decoder))
        case .subclass: self = .subclass(try Subclass(from: decoder))
        case .species: self = .species(try Species(from: decoder))
        case .background: self = .background
        case .feat: self = .feat(try Feat(from: decoder))
        case .feature: self = .feature
        case .weapon: self = .weapon(try Weapon(from: decoder))
        case .armor: self = .armor(try Armor(from: decoder))
        case .gear: self = .gear(try Item(from: decoder))
        case .spell: self = .spell(try Spell(from: decoder))
        case .rule: self = .rule
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(kind, forKey: .kind)
        switch self {
        case .characterClass(let value): try value.encode(to: encoder)
        case .subclass(let value): try value.encode(to: encoder)
        case .species(let value): try value.encode(to: encoder)
        case .weapon(let value): try value.encode(to: encoder)
        case .armor(let value): try value.encode(to: encoder)
        case .gear(let value): try value.encode(to: encoder)
        case .spell(let value): try value.encode(to: encoder)
        case .feat(let value): try value.encode(to: encoder)
        case .background, .feature, .rule: break
        }
    }
}

// MARK: - Character options

/// Features and proficiencies are grants, not fields.
struct CharacterClass: Codable, Equatable, Sendable {
    /// Sides of the Hit Point Die.
    var hitDie: Int
    var primaryAbilities: [Ability]
    var spellcastingAbility: Ability?
}

struct Subclass: Codable, Equatable, Sendable {
    let characterClass: EntryID

    private enum CodingKeys: String, CodingKey {
        case characterClass = "class"
    }
}

struct Species: Codable, Equatable, Sendable {
    enum Size: String, Codable, Sendable {
        case small
        case medium
    }

    /// More than one means the player picks.
    var sizes: [Size]
    /// In feet.
    var speed: Int
}

struct Feat: Codable, Equatable, Sendable {
    /// Whether it can be taken more than once.
    var isRepeatable: Bool

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isRepeatable = try container.decodeFlag(.isRepeatable)
    }
}

// MARK: - Items

/// The fields every item has.
struct Item: Codable, Equatable, Sendable {
    enum Rarity: String, Codable, Sendable {
        case common
        case uncommon
        case rare
        case veryRare
        case legendary
        case artifact
    }

    /// In pounds.
    var weight: Double?
    var costInCopper: Int?
    /// Nil for items that aren't magic.
    var rarity: Rarity?
    var requiresAttunement: Bool

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        weight = try container.decodeIfPresent(Double.self, forKey: .weight)
        costInCopper = try container.decodeIfPresent(Int.self, forKey: .costInCopper)
        rarity = try container.decodeIfPresent(Rarity.self, forKey: .rarity)
        requiresAttunement = try container.decodeFlag(.requiresAttunement)
    }
}

struct Weapon: Codable, Equatable, Sendable {
    enum Property: String, Codable, Sendable {
        case ammunition
        case finesse
        case heavy
        case light
        case loading
        case reach
        case thrown
        case twoHanded
    }

    struct Damage: Codable, Equatable, Sendable {
        var amount: Formula
        var type: DamageType
    }

    /// In feet.
    struct Distance: Codable, Equatable, Sendable {
        var normal: Int
        var long: Int
    }

    var item: Item
    var category: WeaponCategory
    var range: AttackRange
    var damage: Damage
    /// The damage when held in two hands, for Versatile weapons.
    var versatileDamage: Formula?
    var properties: [Property]
    /// For ranged and thrown weapons.
    var distance: Distance?
    /// The rule for this weapon's mastery property.
    var mastery: EntryID?
    /// Added to attack and damage rolls with this weapon.
    var magicBonus: Int?

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        item = try container.decode(Item.self, forKey: .item)
        category = try container.decode(WeaponCategory.self, forKey: .category)
        range = try container.decode(AttackRange.self, forKey: .range)
        damage = try container.decode(Damage.self, forKey: .damage)
        versatileDamage = try container.decodeIfPresent(Formula.self, forKey: .versatileDamage)
        properties = try container.decodeList(.properties)
        distance = try container.decodeIfPresent(Distance.self, forKey: .distance)
        mastery = try container.decodeIfPresent(EntryID.self, forKey: .mastery)
        magicBonus = try container.decodeIfPresent(Int.self, forKey: .magicBonus)
    }
}

struct Armor: Codable, Equatable, Sendable {
    var item: Item
    /// Also decides how much Dexterity adds.
    var category: ArmorCategory
    /// The base Armor Class, or a shield's bonus.
    var armorClass: Int
    var strengthRequirement: Int?
    var hasStealthDisadvantage: Bool
    var magicBonus: Int?

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        item = try container.decode(Item.self, forKey: .item)
        category = try container.decode(ArmorCategory.self, forKey: .category)
        armorClass = try container.decode(Int.self, forKey: .armorClass)
        strengthRequirement = try container.decodeIfPresent(Int.self, forKey: .strengthRequirement)
        hasStealthDisadvantage = try container.decodeFlag(.hasStealthDisadvantage)
        magicBonus = try container.decodeIfPresent(Int.self, forKey: .magicBonus)
    }
}

// MARK: - Spells

/// What casting does is an action in the entry's grants. Class spell lists are
/// tags, such as `wizard-spell`.
struct Spell: Codable, Equatable, Sendable {
    enum School: String, Codable, Sendable {
        case abjuration
        case conjuration
        case divination
        case enchantment
        case evocation
        case illusion
        case necromancy
        case transmutation
    }

    /// 0 for cantrips.
    var level: Int
    var school: School
    var castingTime: String
    var range: String
    var duration: String
    var isVerbal: Bool
    var isSomatic: Bool
    var material: String?
    var isConcentration: Bool
    var isRitual: Bool

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        level = try container.decode(Int.self, forKey: .level)
        school = try container.decode(School.self, forKey: .school)
        castingTime = try container.decode(String.self, forKey: .castingTime)
        range = try container.decode(String.self, forKey: .range)
        duration = try container.decode(String.self, forKey: .duration)
        isVerbal = try container.decodeFlag(.isVerbal)
        isSomatic = try container.decodeFlag(.isSomatic)
        material = try container.decodeIfPresent(String.self, forKey: .material)
        isConcentration = try container.decodeFlag(.isConcentration)
        isRitual = try container.decodeFlag(.isRitual)
    }
}
