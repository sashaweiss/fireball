import Foundation

// How the rules vocabulary reads on the sheet.

private func words(_ camelCase: String) -> String {
    camelCase.reduce("") { result, character in
        if result.isEmpty { return character.uppercased() }
        return result + (character.isUppercase ? " \(character)" : "\(character)")
    }
}

extension Ability {
    var name: String {
        switch self {
        case .str: "Strength"
        case .dex: "Dexterity"
        case .con: "Constitution"
        case .int: "Intelligence"
        case .wis: "Wisdom"
        case .cha: "Charisma"
        }
    }
}

extension Skill {
    var name: String {
        switch self {
        case .sleightOfHand: "Sleight of Hand"
        default: words(rawValue)
        }
    }

    var ability: Ability {
        switch self {
        case .athletics: .str
        case .acrobatics, .sleightOfHand, .stealth: .dex
        case .arcana, .history, .investigation, .nature, .religion: .int
        case .animalHandling, .insight, .medicine, .perception, .survival: .wis
        case .deception, .intimidation, .performance, .persuasion: .cha
        }
    }
}

extension RollModeGrant.Mode {
    var name: String { words(rawValue) }
}

extension StatusCondition {
    var name: String { words(rawValue) }
}

extension Weapon.Property {
    var name: String {
        switch self {
        case .twoHanded: "Two-Handed"
        default: words(rawValue)
        }
    }
}

extension Proficiency {
    var name: String {
        switch self {
        case .savingThrow(let ability): "\(ability.name) saving throws"
        case .skill(let skill): skill.name
        case .weapon(let category): "\(words(category.rawValue)) weapons"
        case .martialWeapons(let property): "Martial weapons with \(property.name)"
        case .namedWeapon(let name): name
        case .armor(.shield): "Shields"
        case .armor(let category): "\(words(category.rawValue)) armor"
        case .tool(let name), .language(let name): name
        }
    }
}

extension Movement {
    var name: String {
        switch self {
        case .walk: "Speed"
        case .fly, .climb, .swim, .burrow: "\(words(rawValue)) Speed"
        }
    }
}

extension Stat {
    var name: String {
        switch self {
        case .armorClass: "Armor Class"
        case .armorClassBase: "Armor Class without shields or bonuses"
        case .hitPointMaximum: "Hit point maximum"
        case .initiative: "Initiative"
        case .spellAttack: "Spell attack rolls"
        case .spellSaveDC: "Spell save DC"
        case .untrainedChecks: "Ability checks without proficiency"
        case .attacksPerAction: "Attacks per Attack action"
        case .criticalRange: "d20 results that are critical hits"
        case .unarmedAttack: "Unarmed Strike attack rolls"
        case .unarmedDamage: "Unarmed Strike damage"
        case .attunements: "Items you can attune to"
        case .infusedItems: "Items you can have infused at once"
        case .speed(let movement): movement.name
        case .sense(let sense): "\(words(sense.rawValue)) range"
        case .abilityScore(let ability): "\(ability.name) score"
        case .savingThrow(let ability): "\(ability?.name ?? "All") saving throws"
        case .abilityCheck(let ability): "\(ability?.name ?? "All ability") checks"
        case .skill(let skill): "\(skill.name) checks"
        case .weaponAttack(let range): "\(words(range.rawValue)) weapon attack rolls"
        case .weaponDamage(let range): "\(words(range.rawValue)) weapon damage"
        }
    }
}

extension D20Test {
    var name: String {
        switch self {
        case .attack: "Attack rolls"
        case .initiative: "Initiative"
        case .deathSave: "Death Saving Throws"
        case .savingThrow(let ability): "\(ability?.name ?? "All") saving throws"
        case .abilityCheck(let ability): "\(ability?.name ?? "All ability") checks"
        case .skill(let skill): "\(skill.name) checks"
        }
    }
}
