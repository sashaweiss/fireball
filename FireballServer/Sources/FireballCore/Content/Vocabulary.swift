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
}

/// Splits `name.argument`.
private func parseArgument(_ string: String) -> (name: String, argument: String?) {
    guard let dot = string.firstIndex(of: ".") else { return (string, nil) }
    return (String(string[..<dot]), String(string[string.index(after: dot)...]))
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
    case speed
    case darkvision
    case spellAttack
    case spellSaveDC
    case abilityScore(Ability)
    case savingThrow(Ability)
    case skill(Skill)
    case weaponAttack(AttackRange)
    case weaponDamage(AttackRange)

    private static let simple: [Stat] = [
        .armorClass,
        .armorClassBase,
        .hitPointMaximum,
        .initiative,
        .speed,
        .darkvision,
        .spellAttack,
        .spellSaveDC,
    ]

    init(string: String) throws {
        if let stat = Self.simple.first(where: { $0.string == string }) {
            self = stat
            return
        }
        let (name, argument) = parseArgument(string)
        let stat: Stat? = switch name {
        case "abilityScore": argument.flatMap { Ability(rawValue: $0) }.map { .abilityScore($0) }
        case "savingThrow": argument.flatMap { Ability(rawValue: $0) }.map { .savingThrow($0) }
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
        case .speed: "speed"
        case .darkvision: "darkvision"
        case .spellAttack: "spellAttack"
        case .spellSaveDC: "spellSaveDC"
        case .abilityScore(let ability): "abilityScore.\(ability.rawValue)"
        case .savingThrow(let ability): "savingThrow.\(ability.rawValue)"
        case .skill(let skill): "skill.\(skill.rawValue)"
        case .weaponAttack(let range): "weaponAttack.\(range.rawValue)"
        case .weaponDamage(let range): "weaponDamage.\(range.rawValue)"
        }
    }
}

/// Written as `skill.athletics`, `weapon.martial`, or `tool.Dice`.
enum Proficiency: StringCodable {
    case savingThrow(Ability)
    case skill(Skill)
    case weapon(WeaponCategory)
    case armor(ArmorCategory)
    case tool(String)
    case language(String)

    init(string: String) throws {
        let (name, argument) = parseArgument(string)
        let proficiency: Proficiency? = switch name {
        case "savingThrow": argument.flatMap { Ability(rawValue: $0) }.map { .savingThrow($0) }
        case "skill": argument.flatMap { Skill(rawValue: $0) }.map { .skill($0) }
        case "weapon": argument.flatMap { WeaponCategory(rawValue: $0) }.map { .weapon($0) }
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
        case .armor(let category): "armor.\(category.rawValue)"
        case .tool(let name): "tool.\(name)"
        case .language(let name): "language.\(name)"
        }
    }
}
