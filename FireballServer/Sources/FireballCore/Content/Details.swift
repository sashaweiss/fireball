import Foundation

/// What an entry is, with the fields specific to that kind. Written as an
/// object with a `kind`, alongside the value's own fields.
enum Details: Codable, Equatable, Sendable {
    case characterClass(CharacterClass)
    case subclass(Subclass)
    case race(Race)
    case subrace(Subrace)
    case background(Background)
    case feat(Feat)
    case classFeature(ClassFeature)
    case racialTrait
    case backgroundFeature
    case weapon(Weapon)
    case armor(Armor)
    case gear(Item)
    case variant(Variant)
    case spell(Spell)
    case rule

    enum Kind: String, Codable, CaseIterable, Sendable {
        case characterClass = "class"
        case subclass
        case race
        case subrace
        case background
        case feat
        case classFeature
        case racialTrait
        case backgroundFeature
        case weapon
        case armor
        case gear
        case variant
        case spell
        case rule

        var isFeature: Bool {
            switch self {
            case .classFeature, .racialTrait, .backgroundFeature: true
            case .characterClass, .subclass, .race, .subrace, .background, .feat, .weapon, .armor,
                 .gear, .variant, .spell, .rule:
                false
            }
        }
    }

    var kind: Kind {
        switch self {
        case .characterClass: .characterClass
        case .subclass: .subclass
        case .race: .race
        case .subrace: .subrace
        case .background: .background
        case .feat: .feat
        case .classFeature: .classFeature
        case .racialTrait: .racialTrait
        case .backgroundFeature: .backgroundFeature
        case .weapon: .weapon
        case .armor: .armor
        case .gear: .gear
        case .variant: .variant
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
        case .variant(let variant): variant.item
        case .characterClass, .subclass, .race, .subrace, .background, .feat, .classFeature,
             .racialTrait, .backgroundFeature, .spell, .rule:
            nil
        }
    }

    /// For a variant, what it's a version of.
    var itemKind: Variant.Bases.Kind? {
        switch self {
        case .weapon: .weapon
        case .armor: .armor
        case .gear: .gear
        case .variant(let variant): variant.bases.kind
        case .characterClass, .subclass, .race, .subrace, .background, .feat, .classFeature,
             .racialTrait, .backgroundFeature, .spell, .rule:
            nil
        }
    }

    /// For a subclass, its class.
    /// The sheet warns if the character doesn't meet these.
    var prerequisites: Prerequisites? {
        switch self {
        case .feat(let feat): feat.prerequisites
        case .classFeature(let feature): feature.prerequisites
        default: nil
        }
    }

    var subclassOf: EntryID? {
        switch self {
        case .subclass(let subclass): subclass.characterClass
        default: nil
        }
    }

    var spell: Spell? {
        switch self {
        case .spell(let spell): spell
        default: nil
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
        case .race: self = .race(try Race(from: decoder))
        case .subrace: self = .subrace(try Subrace(from: decoder))
        case .background: self = .background(try Background(from: decoder))
        case .feat: self = .feat(try Feat(from: decoder))
        case .classFeature: self = .classFeature(try ClassFeature(from: decoder))
        case .racialTrait: self = .racialTrait
        case .backgroundFeature: self = .backgroundFeature
        case .weapon: self = .weapon(try Weapon(from: decoder))
        case .armor: self = .armor(try Armor(from: decoder))
        case .gear: self = .gear(try Item(from: decoder))
        case .variant: self = .variant(try Variant(from: decoder))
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
        case .race(let value): try value.encode(to: encoder)
        case .subrace(let value): try value.encode(to: encoder)
        case .weapon(let value): try value.encode(to: encoder)
        case .armor(let value): try value.encode(to: encoder)
        case .gear(let value): try value.encode(to: encoder)
        case .variant(let value): try value.encode(to: encoder)
        case .background(let value): try value.encode(to: encoder)
        case .spell(let value): try value.encode(to: encoder)
        case .feat(let value): try value.encode(to: encoder)
        case .classFeature(let value): try value.encode(to: encoder)
        case .racialTrait, .backgroundFeature, .rule: break
        }
    }
}

// MARK: - Character options

/// Features and proficiencies are grants, not fields.
struct CharacterClass: Codable, Equatable, Sendable {
    /// Sides of the Hit Die.
    var hitDie: Int
    var primaryAbilities: [Ability]
    /// Whether multiclassing needs all of the primary abilities, not just one.
    var needsAllPrimaryAbilities: Bool
    var spellcasting: Spellcasting?
    var startingEquipment: [EquipmentChoice]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        hitDie = try container.decode(Int.self, forKey: .hitDie)
        primaryAbilities = try container.decode([Ability].self, forKey: .primaryAbilities)
        needsAllPrimaryAbilities = try container.decodeFlag(.needsAllPrimaryAbilities)
        spellcasting = try container.decodeIfPresent(Spellcasting.self, forKey: .spellcasting)
        startingEquipment = try container.decodeList(.startingEquipment)
    }
}

/// Which spells a class can prepare is up to its choices.
struct Spellcasting: Codable, Equatable, Sendable {
    /// How fast spell slots grow with level.
    enum Slots: String, Codable, CaseIterable, Sendable {
        case full
        /// From level 2.
        case half
        /// From level 1, as for an Artificer.
        case halfRoundedUp
        case third
        /// Pact Magic: few slots, all of the highest level.
        case pact
    }

    var ability: Ability
    var slots: Slots
    /// Whether spells known or prepared for the class can be cast as rituals.
    var canCastRituals: Bool

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ability = try container.decode(Ability.self, forKey: .ability)
        slots = try container.decode(Slots.self, forKey: .slots)
        canCastRituals = try container.decodeFlag(.canCastRituals)
    }
}

/// One line of a class's or background's starting equipment, such as "(a) a
/// rapier or (b) a longsword". The player picks one of the options.
struct EquipmentChoice: Codable, Equatable, Sendable {
    var options: [Equipment]
}

/// Items and money that a character can start with.
struct Equipment: Codable, Equatable, Sendable {
    /// Something the player picks, such as "any simple weapon".
    struct Pick: Codable, Equatable, Sendable {
        var name: String
        var quantity: Int
        var from: ChoiceSource.EntryFilter
    }

    struct Quantity: Codable, Equatable, Sendable {
        var item: EntryID
        var quantity: Int
    }

    var items: [Quantity]
    var picks: [Pick]
    var copper: Int
    /// Anything the lists can't say.
    var note: String?

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        items = try container.decodeList(.items)
        picks = try container.decodeList(.picks)
        copper = try container.decodeIfPresent(Int.self, forKey: .copper) ?? 0
        note = try container.decodeIfPresent(String.self, forKey: .note)
    }
}

struct Subclass: Codable, Equatable, Sendable {
    let characterClass: EntryID
    var spellcasting: Spellcasting?

    private enum CodingKeys: String, CodingKey {
        case characterClass = "class"
        case spellcasting
    }
}

struct Background: Codable, Equatable, Sendable {
    var startingEquipment: [EquipmentChoice]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        startingEquipment = try container.decodeList(.startingEquipment)
    }
}

struct Race: Codable, Equatable, Sendable {
    enum Size: String, Codable, Sendable {
        case small
        case medium
    }

    /// More than one means the player picks.
    var sizes: [Size]
    /// In feet.
    var speed: Int
}

/// Races that have these offer them with a choice.
struct Subrace: Codable, Equatable, Sendable {
    let race: EntryID
}

struct Feat: Codable, Equatable, Sendable {
    /// Whether it can be taken more than once.
    var isRepeatable: Bool
    var prerequisites: Prerequisites?

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isRepeatable = try container.decodeFlag(.isRepeatable)
        prerequisites = try container.decodeIfPresent(Prerequisites.self, forKey: .prerequisites)
    }
}

struct ClassFeature: Codable, Equatable, Sendable {
    /// For features that the player picks, such as Eldritch Invocations. An
    /// entry's `minimumLevel` covers levels.
    var prerequisites: Prerequisites?
}

struct Prerequisites: Codable, Equatable, Sendable {
    /// One of these has to be at least `minimumScore`. Empty for no limit.
    var abilities: [Ability]
    var minimumScore: Int
    /// All of these.
    var proficiencies: [Proficiency]
    /// One of these, such as a race, spell, or another feat. Empty for no limit.
    var entries: [EntryID]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        abilities = try container.decodeList(.abilities)
        minimumScore = try container.decodeIfPresent(Int.self, forKey: .minimumScore) ?? 13
        proficiencies = try container.decodeList(.proficiencies)
        entries = try container.decodeList(.entries)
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
    enum Property: String, Codable, CaseIterable, Sendable {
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
    /// The kind of weapon this is, for proficiency with it by name. Nil if it's
    /// the same as the entry's name.
    var baseWeapon: String?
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
        baseWeapon = try container.decodeIfPresent(String.self, forKey: .baseWeapon)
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

/// A magic item that comes as any of several ordinary ones, such as Flame
/// Tongue. Which one is up to the inventory item.
struct Variant: Codable, Equatable, Sendable {
    struct Bases: Codable, Equatable, Sendable {
        enum Kind: String, Codable, Sendable {
            case weapon
            case armor
            case gear
        }

        var kind: Kind
        /// Nil for both.
        var range: AttackRange?
        /// Only weapons with this. Nil for any.
        var property: Weapon.Property?
        /// Empty for any.
        var armorCategories: [ArmorCategory]
        /// Only these and copies of them. Empty for any.
        var items: [EntryID]

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            kind = try container.decode(Kind.self, forKey: .kind)
            range = try container.decodeIfPresent(AttackRange.self, forKey: .range)
            property = try container.decodeIfPresent(Weapon.Property.self, forKey: .property)
            armorCategories = try container.decodeList(.armorCategories)
            items = try container.decodeList(.items)
        }

        func matches(_ entry: Entry) -> Bool {
            // A weapon that started as a copy of a Longsword counts as one.
            guard
                items.isEmpty || !Set(items).isDisjoint(with: [entry.id] + entry.copiedFrom),
                entry.details.item?.rarity == nil
            else { return false }
            return switch (kind, entry.details) {
            case (.weapon, .weapon(let weapon)):
                (range == nil || weapon.range == range)
                    && property.map { weapon.properties.contains($0) } != false
            case (.armor, .armor(let armor)):
                armorCategories.isEmpty || armorCategories.contains(armor.category)
            case (.gear, .gear):
                true
            default:
                false
            }
        }
    }

    var item: Item
    var bases: Bases
    var magicBonus: Int?
    /// Added to `magicBonus`, for one that grows with level.
    var extraMagicBonus: Formula?
    /// One that a weapon doesn't have anymore, such as loading.
    var removedProperty: Weapon.Property?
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
