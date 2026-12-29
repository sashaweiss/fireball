import Foundation

enum Ability: String, Codable, CodingKeyRepresentable, CaseIterable, Sendable {
    case str
    case dex
    case con
    case int
    case wis
    case cha
}

enum Skill: String, Codable, CaseIterable, Sendable {
    case acrobatics
    case animalHandling
    case arcana
    case athletics
    case deception
    case history
    case insight
    case intimidation
    case investigation
    case medicine
    case nature
    case perception
    case performance
    case persuasion
    case religion
    case sleightOfHand
    case stealth
    case survival
}

enum DamageType: String, Codable, CaseIterable, Sendable {
    case acid
    case bludgeoning
    case cold
    case fire
    case force
    case lightning
    case necrotic
    case piercing
    case poison
    case psychic
    case radiant
    case slashing
    case thunder
}

enum WeaponCategory: String, Codable, CaseIterable, Sendable {
    case simple
    case martial
}

enum AttackRange: String, Codable, CaseIterable, Sendable {
    case melee
    case ranged
}

enum ArmorCategory: String, Codable, CaseIterable, Sendable {
    case light
    case medium
    case heavy
    case shield

    var isShield: Bool {
        switch self {
        case .shield: true
        case .light, .medium, .heavy: false
        }
    }
}

/// When a modifier applies.
enum Condition: String, Codable, CaseIterable, Sendable {
    case wearingArmor
    case notWearingArmor
    case notWearingHeavyArmor
    case notUsingShield
    /// Wearing armor that needs more Strength.
    case slowedByArmor
}

/// The conditions in the rules glossary.
enum StatusCondition: String, Codable, CaseIterable, Sendable {
    case blinded
    case charmed
    case deafened
    case exhaustion
    case frightened
    case grappled
    case incapacitated
    case invisible
    case paralyzed
    case petrified
    case poisoned
    case prone
    case restrained
    case stunned
    case unconscious
}

enum Movement: String, Codable, CaseIterable, Sendable {
    case walk
    case fly
    case climb
    case swim
    case burrow
}

enum Sense: String, Codable, CaseIterable, Sendable {
    case darkvision
    case blindsight
    case tremorsense
    case truesight
}

/// Splits `name.argument`.
private func parseArgument(_ string: String) -> (name: String, argument: String?) {
    guard let dot = string.firstIndex(of: ".") else { return (string, nil) }
    return (String(string[..<dot]), String(string[string.index(after: dot)...]))
}

/// Reads the argument of a name like `savingThrow.wis`, where `all` is nil.
private func parseAbility(_ argument: String?) -> Ability?? {
    guard argument != "all" else { return .some(nil) }
    return argument.flatMap { Ability(rawValue: $0) }.map { .some($0) }
}

/// A number on the sheet that modifiers can change. Written as `armorClass`,
/// or with an argument, as in `skill.stealth`.
enum Stat: StringCodable {
    case armorClass
    /// Armor Class before shields and bonuses, for features that replace the
    /// usual calculation.
    case armorClassBase
    case hitPointMaximum
    case initiative
    case spellAttack
    case spellSaveDC
    /// Ability checks without proficiency, including skills.
    case untrainedChecks
    case attacksPerAction
    /// How many d20 results are a Critical Hit: 2 means 19 and 20.
    case criticalRange
    case unarmedAttack
    case unarmedDamage
    /// How many items the character can attune to.
    case attunements
    /// How many items can have the character's infusions at once.
    case infusedItems
    case speed(Movement)
    case sense(Sense)
    case abilityScore(Ability)
    /// Nil for all saving throws.
    case savingThrow(Ability?)
    /// Nil for all ability checks. Includes skills and Initiative.
    case abilityCheck(Ability?)
    case skill(Skill)
    case weaponAttack(AttackRange)
    case weaponDamage(AttackRange)

    /// Whether it's a number that spells use, so it can be for some classes' only.
    var isForSpells: Bool {
        switch self {
        case .spellAttack, .spellSaveDC: true
        case .armorClass, .armorClassBase, .hitPointMaximum, .initiative, .untrainedChecks,
             .attacksPerAction, .criticalRange, .unarmedAttack, .unarmedDamage, .attunements,
             .infusedItems, .speed, .sense, .abilityScore, .savingThrow, .abilityCheck, .skill,
             .weaponAttack, .weaponDamage:
            false
        }
    }

    private static let simple: [Stat] = [
        .armorClass,
        .armorClassBase,
        .hitPointMaximum,
        .initiative,
        .spellAttack,
        .spellSaveDC,
        .untrainedChecks,
        .attacksPerAction,
        .criticalRange,
        .unarmedAttack,
        .unarmedDamage,
        .attunements,
        .infusedItems,
    ]

    /// Every stat, for the creators to list.
    static var all: [Stat] {
        let abilities = Ability.allCases.map { Optional($0) } + [nil]
        return simple + Movement.allCases.map { .speed($0) } + Sense.allCases.map { .sense($0) }
            + Ability.allCases.map { .abilityScore($0) } + abilities.map { .savingThrow($0) }
            + abilities.map { .abilityCheck($0) } + Skill.allCases.map { .skill($0) }
            + AttackRange.allCases.flatMap { [.weaponAttack($0), .weaponDamage($0)] }
    }

    init(string: String) throws {
        if let stat = Self.simple.first(where: { $0.string == string }) {
            self = stat
            return
        }
        let (name, argument) = parseArgument(string)
        let stat: Stat? = switch name {
        case "speed": argument.flatMap { Movement(rawValue: $0) }.map { .speed($0) }
        case "sense": argument.flatMap { Sense(rawValue: $0) }.map { .sense($0) }
        case "abilityScore": argument.flatMap { Ability(rawValue: $0) }.map { .abilityScore($0) }
        case "savingThrow": parseAbility(argument).map { .savingThrow($0) }
        case "abilityCheck": parseAbility(argument).map { .abilityCheck($0) }
        case "skill": argument.flatMap { Skill(rawValue: $0) }.map { .skill($0) }
        case "weaponAttack":
            argument.flatMap { AttackRange(rawValue: $0) }.map { .weaponAttack($0) }
        case "weaponDamage":
            argument.flatMap { AttackRange(rawValue: $0) }.map { .weaponDamage($0) }
        default: nil
        }
        guard let stat else { throw ParseError("unknown stat '\(string)'") }
        self = stat
    }

    var string: String {
        switch self {
        case .armorClass: "armorClass"
        case .armorClassBase: "armorClassBase"
        case .hitPointMaximum: "hitPointMaximum"
        case .initiative: "initiative"
        case .spellAttack: "spellAttack"
        case .spellSaveDC: "spellSaveDC"
        case .untrainedChecks: "untrainedChecks"
        case .attacksPerAction: "attacksPerAction"
        case .criticalRange: "criticalRange"
        case .unarmedAttack: "unarmedAttack"
        case .unarmedDamage: "unarmedDamage"
        case .attunements: "attunements"
        case .infusedItems: "infusedItems"
        case .speed(let movement): "speed.\(movement.rawValue)"
        case .sense(let sense): "sense.\(sense.rawValue)"
        case .abilityScore(let ability): "abilityScore.\(ability.rawValue)"
        case .savingThrow(let ability): "savingThrow.\(ability?.rawValue ?? "all")"
        case .abilityCheck(let ability): "abilityCheck.\(ability?.rawValue ?? "all")"
        case .skill(let skill): "skill.\(skill.rawValue)"
        case .weaponAttack(let range): "weaponAttack.\(range.rawValue)"
        case .weaponDamage(let range): "weaponDamage.\(range.rawValue)"
        }
    }
}

/// A d20 roll that can have Advantage. Written like a stat.
enum D20Test: StringCodable {
    case attack
    case initiative
    case deathSave
    case savingThrow(Ability?)
    case abilityCheck(Ability?)
    case skill(Skill)

    static var all: [D20Test] {
        let abilities = Ability.allCases.map { Optional($0) } + [nil]
        return [.attack, .initiative, .deathSave] + abilities.map { .savingThrow($0) }
            + abilities.map { .abilityCheck($0) } + Skill.allCases.map { .skill($0) }
    }

    init(string: String) throws {
        let (name, argument) = parseArgument(string)
        let test: D20Test? = switch name {
        case "attack" where argument == nil: .attack
        case "initiative" where argument == nil: .initiative
        case "deathSave" where argument == nil: .deathSave
        case "savingThrow": parseAbility(argument).map { .savingThrow($0) }
        case "abilityCheck": parseAbility(argument).map { .abilityCheck($0) }
        case "skill": argument.flatMap { Skill(rawValue: $0) }.map { .skill($0) }
        default: nil
        }
        guard let test else { throw ParseError("unknown roll '\(string)'") }
        self = test
    }

    var string: String {
        switch self {
        case .attack: "attack"
        case .initiative: "initiative"
        case .deathSave: "deathSave"
        case .savingThrow(let ability): "savingThrow.\(ability?.rawValue ?? "all")"
        case .abilityCheck(let ability): "abilityCheck.\(ability?.rawValue ?? "all")"
        case .skill(let skill): "skill.\(skill.rawValue)"
        }
    }
}

/// Written as `skill.athletics`, `weapon.martial`, or `tool.Dice`.
enum Proficiency: StringCodable {
    case savingThrow(Ability)
    case skill(Skill)
    case weapon(WeaponCategory)
    /// Only Martial weapons with a property, as in `weapon.martial.light`.
    case martialWeapons(Weapon.Property)
    /// One kind of weapon by name, as in `weapon.Longsword`.
    case namedWeapon(String)
    case armor(ArmorCategory)
    case tool(String)
    case language(String)

    /// Neither simple nor martial, and no item is one.
    static let improvisedWeapons = Proficiency.namedWeapon("Improvised weapons")

    /// Every one that isn't up to the content.
    static var standard: [Proficiency] {
        Ability.allCases.map { .savingThrow($0) } + Skill.allCases.map { .skill($0) }
            + WeaponCategory.allCases.map { .weapon($0) }
            + Weapon.Property.allCases.map { .martialWeapons($0) }
            + [improvisedWeapons] + ArmorCategory.allCases.map { .armor($0) }
    }

    init(string: String) throws {
        let (name, argument) = parseArgument(string)
        let proficiency: Proficiency? = switch name {
        case "savingThrow": argument.flatMap { Ability(rawValue: $0) }.map { .savingThrow($0) }
        case "skill": argument.flatMap { Skill(rawValue: $0) }.map { .skill($0) }
        case "weapon": argument.flatMap { argument in
                let (category, property) = parseArgument(argument)
                guard let property else {
                    if let category = WeaponCategory(rawValue: category) { return .weapon(category) }
                    return category.first?.isUppercase == true ? .namedWeapon(category) : nil
                }
                guard category == "martial" else { return nil }
                return Weapon.Property(rawValue: property).map { .martialWeapons($0) }
            }
        case "armor": argument.flatMap { ArmorCategory(rawValue: $0) }.map { .armor($0) }
        case "tool": argument.flatMap { $0.isEmpty ? nil : .tool($0) }
        case "language": argument.flatMap { $0.isEmpty ? nil : .language($0) }
        default: nil
        }
        guard let proficiency else { throw ParseError("unknown proficiency '\(string)'") }
        self = proficiency
    }

    var string: String {
        switch self {
        case .savingThrow(let ability): "savingThrow.\(ability.rawValue)"
        case .skill(let skill): "skill.\(skill.rawValue)"
        case .weapon(let category): "weapon.\(category.rawValue)"
        case .martialWeapons(let property): "weapon.martial.\(property.rawValue)"
        case .namedWeapon(let name): "weapon.\(name)"
        case .armor(let category): "armor.\(category.rawValue)"
        case .tool(let name): "tool.\(name)"
        case .language(let name): "language.\(name)"
        }
    }
}
