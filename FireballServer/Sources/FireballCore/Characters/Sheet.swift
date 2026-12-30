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

    /// Whether a d20 roll has Advantage, and what the player should consider.
    struct RollMode: Encodable, Equatable, Sendable {
        /// Nil if there's neither, or both.
        var mode: RollModeGrant.Mode?
        /// Added to the roll, for bonuses that are dice.
        var bonus: Amount?
        /// What lower results on the d20 count as.
        var minimum: Int?
        var notes: [String] = []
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
        let check: Value
        let checkMode: RollMode
        let save: Value
        let saveMode: RollMode
        let isSaveProficient: Bool
    }

    struct SkillSummary: Encodable, Sendable {
        let id: Skill
        let name: String
        let ability: Ability
        let bonus: Value
        let mode: RollMode
        let isProficient: Bool
        let isExpert: Bool
    }

    struct HitPoints: Encodable, Sendable {
        /// A level in a class.
        struct Level: Encodable, Equatable, Sendable {
            let characterClass: EntryID
            let level: Int
            let die: Int
            /// What it gives without a roll.
            let usual: Int
            let amount: Int
            /// Whether it always gives the usual amount.
            let isFixed: Bool
        }

        let maximum: Value
        /// The maximum without the player's modifier and override. Nil if
        /// there are none.
        let usualMaximum: Int?
        let modifier: Int?
        let override: Int?
        let current: Int
        let temporary: Int
        let levels: [Level]
    }

    struct Reference: Encodable, Equatable, Sendable {
        let id: EntryID
        let name: String
    }

    struct Damage: Encodable, Sendable {
        let amount: Amount
        let type: DamageType?
        let perExtra: Amount?
    }

    struct ExtraDamage: Encodable, Sendable {
        let source: Reference
        let damage: Damage
        /// Whether it only applies sometimes, which the player decides.
        let isSituational: Bool
    }

    /// An attack with an equipped weapon, or an Unarmed Strike.
    struct Attack: Encodable, Sendable {
        let name: String
        let entry: EntryID?
        let toHit: Value
        let mode: RollMode
        /// The lowest d20 result that's a Critical Hit.
        let criticalFrom: Int
        let damage: Damage
        let extraDamage: [ExtraDamage]
        let isTwoHanded: Bool
        let range: String
        let properties: [String]
    }

    struct Action: Encodable, Sendable {
        struct Cost: Encodable, Sendable {
            let resource: PartReference
            let name: String
            let amount: Int
            /// If the player decides how much to spend.
            let maximumAmount: Int?
            /// Whether the character doesn't have the resource at all.
            let isMissing: Bool
        }

        struct Save: Encodable, Sendable {
            let ability: Ability
            let dc: Int
            let isHalfOnSuccess: Bool
        }

        struct Healing: Encodable, Sendable {
            let amount: Amount
            let perExtra: Amount?
            let isTemporary: Bool
        }

        struct Slot: Encodable, Sendable {
            /// `slot-3` or `pact`.
            let id: String
            let name: String
            let level: Int
            /// How many levels above the lowest it counts for.
            let extra: Int
            let isAvailable: Bool
        }

        struct Gain: Encodable, Sendable {
            let resource: PartReference
            let name: String
            let amount: Int
            let perExtra: Int
        }

        struct SlotGain: Encodable, Sendable {
            let maximumLevel: Int
            /// Nil for one slot.
            let totalLevels: Int?
            let isPactOnly: Bool
        }

        let id: PartReference
        let name: String
        let source: Reference
        let activation: FireballCore.Action.Activation
        let costs: [Cost]
        let toHit: Value?
        /// Nil if it's not an attack.
        let attackRange: AttackRange?
        let mode: RollMode
        /// Nil if it's not an attack.
        let attackCount: Int?
        let save: Save?
        let damage: [Damage]
        let extraDamage: [ExtraDamage]
        let healing: Healing?
        let roll: Amount?
        let effect: PartReference?
        let consumesItem: Bool
        /// The spell slots to pick one from, if it spends one.
        let slots: [Slot]
        let regains: [Gain]
        let regainsSlots: SlotGain?
        /// False if the character can't pay the costs.
        let isAvailable: Bool
    }

    struct Effect: Encodable, Sendable {
        let id: PartReference
        let name: String
        let source: Reference
        let isActive: Bool
        /// Whether it isn't the character's own, so it's only here while it's on.
        let isApplied: Bool
        let outlastsRest: Bool
    }

    struct Spell: Encodable, Sendable {
        /// One way to cast it.
        struct Casting: Encodable, Sendable {
            /// The slot, `ritual`, `free`, or what grants it.
            let id: String
            let name: String
            let level: Int
            /// The slot it uses, if any: `slot-3` or `pact`.
            var slot: String?
            /// Besides the slot.
            let costs: [Action.Cost]
            /// What it does at this level.
            let actions: [Action]
            let isAvailable: Bool
        }

        struct Influence: Encodable, Sendable {
            let source: Reference
            /// Whether it only applies sometimes, which the player decides.
            let isSituational: Bool
        }

        let id: EntryID
        let name: String
        let source: String
        var details: FireballCore.Spell
        /// What else affects it, in ways that only its own text explains.
        var alsoAffectedBy: [Influence] = []
        var castings: [Casting]
    }

    /// A spell that came with something, such as a subclass, instead of being
    /// picked. The same spell can come from several.
    struct GivenSpell: Encodable, Sendable {
        let id: EntryID
        let name: String
        let source: Reference
        /// The class that led to it, if any.
        let characterClass: EntryID?
        /// The level that gave it, in its class if it has one.
        let level: Int
        /// False for cantrips, spells cast in their own way, and classes that
        /// know their spells instead of preparing them.
        let isAlwaysPrepared: Bool
    }

    /// What a class's own spells use.
    /// A save DC for actions that aren't spells, and don't use a spellcasting
    /// ability.
    struct FeatureDC: Encodable, Sendable {
        /// The class the actions come from, or else the action.
        let name: String
        let sources: [Reference]
        let dc: Int
    }

    struct Spellcasting: Encodable, Sendable {
        /// A class, or an entry that sets the ability for its own spells.
        let source: Reference
        let ability: Ability
        let attack: Value
        let attackMode: RollMode
        let saveDC: Value
    }

    struct SpellSlots: Encodable, Sendable {
        /// `slot-3` or `pact`.
        let id: String
        let name: String
        let level: Int
        let isPact: Bool
        let maximum: Int
        let used: Int

        init(level: Int, isPact: Bool, maximum: Int, used: Int) {
            id = isPact ? "pact" : "slot-\(level)"
            name = isPact ? "Pact slot (level \(level))" : "Level \(level)"
            self.level = level
            self.isPact = isPact
            self.maximum = maximum
            self.used = used
        }
    }

    struct Speed: Encodable, Sendable {
        let id: Movement
        let feet: Value
    }

    struct SenseRange: Encodable, Sendable {
        let id: Sense
        let feet: Value
    }

    struct Resource: Encodable, Sendable {
        struct Recovery: Encodable, Equatable, Sendable {
            let on: FireballCore.Resource.Recovery.Trigger
            /// Nil restores all uses.
            let amount: Amount?
        }

        /// For a pool, only its key.
        let id: PartReference
        let name: String
        /// What gives it. Several can share a pool.
        let sources: [Reference]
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
        let characterClass: EntryID?
        /// The level that gave it, in its class if it has one.
        let level: Int
        /// The feature whose choice picked it, if one did.
        let parent: EntryID?
    }

    /// When one of a feature's scaling values went up, such as Sneak Attack's
    /// dice or how many spells to pick.
    struct Growth: Encodable, Sendable {
        let source: Reference
        /// The feature's name, and the value's if that says more. For how much
        /// there is to pick, the choice's.
        let name: String
        let characterClass: EntryID?
        /// In its class if it has one.
        let level: Int
        let from: Amount
        let to: Amount
    }

    /// The spell slots that went up at a level of a class.
    struct SlotGrowth: Encodable, Sendable {
        struct Change: Encodable, Equatable, Sendable {
            /// The slots' own.
            let slotLevel: Int
            let from: Int
            let to: Int
        }

        let characterClass: EntryID
        let level: Int
        /// These all have one level, so when that goes up, the old ones go to 0.
        let isPact: Bool
        let changes: [Change]
    }

    /// One the character knows, whether or not it's in an item.
    struct Infusion: Encodable, Sendable {
        /// The entry that grants it.
        let id: EntryID
        let name: String
        /// What it can make. Leaves out what isn't installed.
        var items: [Reference]
    }

    struct Item: Encodable, Sendable {
        struct Infusion: Encodable, Sendable {
            let feature: Reference
            /// The ordinary item that the character gets back afterward.
            let returns: Reference?
            let isCarriedByOther: Bool
        }

        let id: UUID
        /// Nil for one that's only text.
        let entry: EntryID?
        let base: EntryID?
        let name: String
        let text: String
        let kind: Details.Kind?
        let quantity: Int
        /// In pounds, for all of them.
        let weight: Double
        let isEquipped: Bool
        let requiresAttunement: Bool
        let isAttuned: Bool
        /// Whether equipping it does anything.
        let canEquip: Bool
        /// Nil if it doesn't have one of the character's.
        let infusion: Infusion?
        let note: String?
        /// Nil for what the character carries.
        let tab: UUID?
    }

    struct InventoryTab: Encodable, Sendable {
        let id: UUID
        let name: String
        /// In pounds.
        let weight: Double
    }

    struct Choice: Encodable, Sendable {
        struct Option: Encodable, Equatable, Sendable {
            let value: String
            let name: String
            /// What else gives the character the same thing.
            var alsoFrom: String?
            /// What the source's text says about it, for options that aren't
            /// entries.
            var text: String?
        }

        let id: ChoiceKey
        let name: String
        /// What asks for it.
        let source: Reference
        /// The class that led to it, if any.
        let characterClass: EntryID?
        /// The level that gave it, in its class if it has one.
        let level: Int
        let count: Int
        /// How often one option can be picked.
        let maximumEach: Int
        /// Whether the player can pick fewer.
        let isOptional: Bool
        let answer: [String]
        /// Saved picks that don't fit.
        let unusedPicks: [String]
        var options: [Option]
        /// Whether it can raise ability scores.
        let affectsAbilityScores: Bool
        /// For where a race's ability score increase goes.
        let increase: Increase?
        /// What entries need one of to be offered.
        var tags: [String] = []

        struct Increase: Encodable, Sendable {
            let amount: Int
            let usual: Ability?
        }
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
    let race: Reference?
    let subrace: Reference?
    let background: Reference?
    let proficiencyBonus: Int
    let abilities: [AbilitySummary]
    let skills: [SkillSummary]
    let passivePerception: Value
    let armorClass: Value
    let initiative: Value
    let initiativeMode: RollMode
    /// Walking.
    let speed: Value
    let otherSpeeds: [Speed]
    let senses: [SenseRange]
    let hitPoints: HitPoints
    let resistances: [DamageType]
    let immunities: [DamageType]
    let conditionImmunities: [String]
    let proficiencies: Proficiencies
    let attacksPerAction: Int
    let attacks: [Attack]
    let actions: [Action]
    let effects: [Effect]
    let spells: [Spell]
    /// Besides those from items.
    let givenSpells: [GivenSpell]
    /// For each class that casts spells, or whose subclass does, then each
    /// entry that sets the ability for its own spells.
    let spellcasting: [Spellcasting]
    let featureDCs: [FeatureDC]
    let spellSlots: [SpellSlots]
    let resources: [Resource]
    let features: [Feature]
    let growth: [Growth]
    let slotGrowth: [SlotGrowth]
    /// Rules to show with whatever comes from each entry, such as its actions.
    let prose: [EntryID: [String]]
    let inventory: [Item]
    /// Besides what the character carries.
    let inventoryTabs: [InventoryTab]
    let maximumAttunements: Int
    let infusions: [Infusion]
    let maximumInfusedItems: Value
    /// Without what's in a tab.
    let carriedWeight: Double
    let coins: PlayerCharacter.Coins
    let choices: [Choice]
    let notes: String
    let backstory: String?
    let description: String?
    let notesTab: PlayerCharacter.NotesTab?
    /// Nil for the usual layout.
    let layout: SheetLayout?
    let appearance: PlayerCharacter.Appearance?
    /// Whether the character uses content that isn't installed.
    let isMissingContent: Bool
    /// Things that need the player's attention.
    let warnings: [String]
    /// Less pressing than warnings, such as a proficiency from two sources.
    let notices: [String]

    static func derive(character: PlayerCharacter, content: Content) -> Sheet {
        var first = Preliminaries(
            abilityModifiers: character.baseAbilities.mapValues { abilityModifier(score: $0) },
        )
        var builder = SheetBuilder(character: character, content: content, preliminaries: first)
        // Features that others replace can lead to more of either.
        for _ in 0..<4 where builder.preliminaries.replaced != first.replaced {
            first.replaced = builder.preliminaries.replaced
            builder = SheetBuilder(character: character, content: content, preliminaries: first)
        }
        if builder.preliminaries.replaced != first.replaced {
            // One replaces what gives it, so there's no answer.
            first.replaced = []
            builder = SheetBuilder(character: character, content: content, preliminaries: first)
        }
        // Increases can change how many picks there are, such as how many
        // spells to prepare, but not the other way around.
        var second = builder.preliminaries
        second.replaced = first.replaced
        if second != first {
            builder = SheetBuilder(character: character, content: content, preliminaries: second)
        }
        return builder.build()
    }
}
