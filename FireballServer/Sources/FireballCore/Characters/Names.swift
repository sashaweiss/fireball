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
        case .armor(.shield): "Shields"
        case .armor(let category): "\(words(category.rawValue)) armor"
        case .tool(let name), .language(let name): name
        }
    }
}
