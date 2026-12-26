import Foundation

/// Everything the character sheet shows, worked out from a character and the
/// rules content. Sent to the browser as JSON.
struct Sheet: Encodable, Sendable {
    /// A number and what it's made of.
    struct Value: Encodable, Equatable, Sendable {
        struct Part: Encodable, Equatable, Sendable {
            let label: String
            let amount: Int
        }

        var parts: [Part] = []

        var total: Int { parts.reduce(0) { $0 + $1.amount } }

        private enum CodingKeys: String, CodingKey {
            case total
            case parts
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(total, forKey: .total)
            try container.encode(parts, forKey: .parts)
        }
    }

    struct ClassSummary: Encodable, Sendable {
        let id: EntryID
        let name: String
        let level: Int
        let hitDie: Int
        let hitDiceUsed: Int
    }

    struct AbilitySummary: Encodable, Sendable {
        let id: Ability
        let score: Value
        let modifier: Int
        let save: Value
        let isSaveProficient: Bool
    }

    struct SkillSummary: Encodable, Sendable {
        let id: Skill
        let name: String
        let ability: Ability
        let bonus: Value
        let isProficient: Bool
        let isExpert: Bool
    }

    struct HitPoints: Encodable, Sendable {
        let maximum: Value
        let current: Int
        let temporary: Int
    }

    struct Reference: Encodable, Equatable, Sendable {
        let id: EntryID
        let name: String
    }

    struct Damage: Encodable, Sendable {
        let amount: Amount
        let type: DamageType
        let perSlotLevel: Amount?
    }

    /// An attack with an equipped weapon, or an Unarmed Strike.
    struct Attack: Encodable, Sendable {
        let name: String
        let entry: EntryID?
        let toHit: Value
        let damage: Damage
        let isTwoHanded: Bool
        let range: String
        let properties: [String]
        /// Only if the character can use it.
        let mastery: Reference?
    }

    struct Action: Encodable, Sendable {
        struct Cost: Encodable, Sendable {
            let resource: PartReference
            let name: String
            let amount: Int
        }

        struct Save: Encodable, Sendable {
            let ability: Ability
            let dc: Int
            let isHalfOnSuccess: Bool
        }

        struct Healing: Encodable, Sendable {
            let amount: Amount
            let perSlotLevel: Amount?
        }

        let id: PartReference
        let name: String
        let source: Reference
        let activation: FireballCore.Action.Activation
        let costs: [Cost]
        let toHit: Value?
        let save: Save?
        let damage: [Damage]
        let healing: Healing?
        /// False if the character can't pay the costs.
        let isAvailable: Bool
    }

    struct Resource: Encodable, Sendable {
        struct Recovery: Encodable, Sendable {
            let on: FireballCore.Resource.Recovery.Trigger
            /// Nil restores all uses.
            let amount: Amount?
        }

        let id: PartReference
        let name: String
        let source: Reference
        let maximum: Int
        let used: Int
        let recovery: [Recovery]
    }

    struct Feature: Encodable, Sendable {
        let id: EntryID
        let name: String
        let text: String
        /// What it came from, such as the class.
        let source: String
        let isFullyAutomated: Bool
    }

    struct Item: Encodable, Sendable {
        let id: UUID
        let entry: EntryID
        let name: String
        let text: String
        let kind: Details.Kind?
        let quantity: Int
        /// In pounds, for all of them.
        let weight: Double
        let isEquipped: Bool
        let requiresAttunement: Bool
        let isAttuned: Bool
    }

    struct Choice: Encodable, Sendable {
        struct Option: Encodable, Equatable, Sendable {
            let value: String
            let name: String
        }

        let id: ChoiceKey
        let name: String
        /// What asks for it.
        let source: Reference
        let count: Int
        /// How often one option can be picked.
        let maximumEach: Int
        let answer: [String]
        let options: [Option]
    }

    struct Proficiencies: Encodable, Sendable {
        var weapons: [String] = []
        var armor: [String] = []
        var tools: [String] = []
        var languages: [String] = []
    }

    let id: UUID
    let name: String
    let level: Int
    let classes: [ClassSummary]
    let species: Reference?
    let background: Reference?
    let proficiencyBonus: Int
    let abilities: [AbilitySummary]
    let skills: [SkillSummary]
    let passivePerception: Int
    let armorClass: Value
    let initiative: Value
    let speed: Value
    let darkvision: Int
    let hitPoints: HitPoints
    let resistances: [DamageType]
    let proficiencies: Proficiencies
    let attacks: [Attack]
    let actions: [Action]
    let resources: [Resource]
    let features: [Feature]
    let inventory: [Item]
    let carriedWeight: Double
    let copper: Int
    let choices: [Choice]
    let notes: String
    /// Things that need the player's attention.
    let warnings: [String]

    static func derive(character: PlayerCharacter, content: Content) -> Sheet {
        var builder = SheetBuilder(character: character, content: content)
        return builder.build()
    }
}
