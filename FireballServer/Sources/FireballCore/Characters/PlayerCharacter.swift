import Foundation

/// A character's choices and current state. Everything else on the sheet is
/// derived from this and the rules content.
struct PlayerCharacter: VersionedFile, Equatable, Identifiable, Sendable {
    static let currentSchemaVersion = 1

    struct ClassLevel: Codable, Equatable, Sendable {
        let id: EntryID
        var level: Int
    }

    struct InventoryItem: Codable, Equatable, Identifiable, Sendable {
        let id: UUID
        let item: EntryID
        var quantity: Int
        var isEquipped: Bool
        var isAttuned: Bool
    }

    let schemaVersion: Int
    let id: UUID
    var name: String
    var species: EntryID?
    var background: EntryID?
    /// The first is the class the character started in.
    var classes: [ClassLevel]
    /// Before any increases.
    var baseAbilities: [Ability: Int]
    /// Answers to the choices that entries grant.
    var answers: [ChoiceKey: [String]]
    var inventory: [InventoryItem]
    var copper: Int
    /// The player's own adjustments, for anything the rules content misses.
    var grants: [LeveledGrant]
    var notes: String

    // Amounts used, not left, so that a new maximum needs no fix-up.
    var damageTaken: Int
    var temporaryHitPoints: Int
    var hitDiceUsed: [EntryID: Int]
    var resourcesUsed: [PartReference: Int]

    init(name: String) {
        schemaVersion = Self.currentSchemaVersion
        id = UUID()
        self.name = name
        classes = []
        baseAbilities = Dictionary(uniqueKeysWithValues: Ability.allCases.map { ($0, 10) })
        answers = [:]
        inventory = []
        copper = 0
        grants = []
        notes = ""
        damageTaken = 0
        temporaryHitPoints = 0
        hitDiceUsed = [:]
        resourcesUsed = [:]
    }

    var level: Int { classes.reduce(0) { $0 + $1.level } }
}

/// Identifies one occurrence of a choice. An entry can be gained more than
/// once, such as a feat chosen at two levels, so this includes the choices that
/// led to it: `srd:class/fighter#feat-4>srd:feat/skilled#skills`.
struct ChoiceKey: StringCodable {
    let path: [PartReference]

    init(parent: ChoiceKey?, entry: EntryID, choice: PartID) {
        path = (parent?.path ?? []) + [PartReference(entry: entry, part: choice)]
    }

    init(string: String) throws {
        path = try string.split(separator: ">", omittingEmptySubsequences: false).map {
            let reference = try PartReference(string: String($0))
            guard reference.entry != nil else { throw ParseError("invalid choice '\(string)'") }
            return reference
        }
    }

    var string: String { path.map { $0.string }.joined(separator: ">") }
}
