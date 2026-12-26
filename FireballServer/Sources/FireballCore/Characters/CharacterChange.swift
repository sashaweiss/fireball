import Foundation

/// A change made from the sheet, sent as the JSON body of
/// `POST /api/characters/<id>/<name>`.
enum CharacterChange: Sendable {
    struct Equip: Codable, Sendable {
        let item: UUID
        let isEquipped: Bool
    }

    struct Attune: Codable, Sendable {
        let item: UUID
        let isAttuned: Bool
    }

    struct HitPoints: Codable, Sendable {
        enum Kind: String, Codable, Sendable {
            case damage
            case healing
            case temporary
        }

        let kind: Kind
        let amount: Int
    }

    /// Pays for an action.
    struct Use: Codable, Sendable {
        let action: PartReference
        /// What the player rolled, for actions that heal them.
        let healing: Int?
    }

    struct SetResource: Codable, Sendable {
        let resource: PartReference
        let used: Int
    }

    struct Rest: Codable, Sendable {
        enum Kind: String, Codable, Sendable {
            case short
            case long
            case dawn
        }

        let kind: Kind
        /// Hit Point Dice spent during a Short Rest, by class.
        let hitDice: [EntryID: Int]?
        /// What the player rolled with them.
        let healing: Int?
    }

    struct AddItem: Codable, Sendable {
        let item: EntryID
        let quantity: Int
    }

    struct SetQuantity: Codable, Sendable {
        let item: UUID
        /// Zero removes the item.
        let quantity: Int
    }

    struct Answer: Codable, Sendable {
        let choice: ChoiceKey
        let answer: [String]
    }

    struct SetGrants: Codable, Sendable {
        let grants: [LeveledGrant]
    }

    /// Replaces the fields that are present.
    struct Profile: Codable, Sendable {
        let name: String?
        let species: EntryID?
        let background: EntryID?
        let classes: [PlayerCharacter.ClassLevel]?
        let baseAbilities: [Ability: Int]?
        let copper: Int?
        let notes: String?
    }

    case equip(Equip)
    case attune(Attune)
    case hitPoints(HitPoints)
    case use(Use)
    case setResource(SetResource)
    case rest(Rest)
    case addItem(AddItem)
    case setQuantity(SetQuantity)
    case answer(Answer)
    case setGrants(SetGrants)
    case profile(Profile)

    /// Nil if there's no change with this name.
    init?(name: String, data: Data) throws {
        switch name {
        case "equip": self = .equip(try StrictJSON.decode(Equip.self, data: data))
        case "attune": self = .attune(try StrictJSON.decode(Attune.self, data: data))
        case "hit-points": self = .hitPoints(try StrictJSON.decode(HitPoints.self, data: data))
        case "use": self = .use(try StrictJSON.decode(Use.self, data: data))
        case "resource": self = .setResource(try StrictJSON.decode(SetResource.self, data: data))
        case "rest": self = .rest(try StrictJSON.decode(Rest.self, data: data))
        case "add-item": self = .addItem(try StrictJSON.decode(AddItem.self, data: data))
        case "quantity": self = .setQuantity(try StrictJSON.decode(SetQuantity.self, data: data))
        case "answer": self = .answer(try StrictJSON.decode(Answer.self, data: data))
        case "grants": self = .setGrants(try StrictJSON.decode(SetGrants.self, data: data))
        case "profile": self = .profile(try StrictJSON.decode(Profile.self, data: data))
        default: return nil
        }
    }

    /// A reason the change isn't allowed, to show the player.
    struct Rejection: Error, CustomStringConvertible {
        let description: String

        init(_ description: String) {
            self.description = description
        }
    }

    private static let amounts = 0...100_000

    func apply(to character: inout PlayerCharacter, content: Content) throws {
        switch self {
        case .equip(let change):
            try Self.equip(change, character: &character, content: content)
        case .attune(let change):
            try Self.attune(change, character: &character, content: content)
        case .hitPoints(let change):
            try Self.check(change.amount)
            switch change.kind {
            case .damage: Self.damage(change.amount, character: &character, content: content)
            case .healing: Self.heal(change.amount, character: &character, content: content)
            // They don't add up, so this replaces any the character has.
            case .temporary: character.temporaryHitPoints = change.amount
            }
        case .use(let change):
            try Self.use(change, character: &character, content: content)
        case .setResource(let change):
            let sheet = Sheet.derive(character: character, content: content)
            guard let resource = sheet.resources.first(where: { $0.id == change.resource }) else {
                throw Rejection("no such resource")
            }
            guard (0...resource.maximum).contains(change.used) else {
                throw Rejection("\(resource.name) has \(resource.maximum) uses")
            }
            character.resourcesUsed[resource.id] = change.used == 0 ? nil : change.used
        case .rest(let change):
            try Self.rest(change, character: &character, content: content)
        case .addItem(let change):
            guard content.entries[change.item]?.details.item != nil else {
                throw Rejection("no such item")
            }
            guard (1...Self.amounts.upperBound).contains(change.quantity) else {
                throw Rejection("the quantity must be at least 1")
            }
            character.inventory.append(PlayerCharacter.InventoryItem(
                id: UUID(),
                item: change.item,
                quantity: change.quantity,
                isEquipped: false,
                isAttuned: false,
            ))
        case .setQuantity(let change):
            try Self.check(change.quantity)
            let index = try Self.index(item: change.item, character: character)
            if change.quantity == 0 {
                character.inventory.remove(at: index)
            } else {
                character.inventory[index].quantity = change.quantity
            }
        case .answer(let change):
            character.answers[change.choice] = change.answer.isEmpty ? nil : change.answer
        case .setGrants(let change):
            let entry = Entry(
                id: ActiveGrants.ownID,
                name: "Your adjustments",
                grants: change.grants,
            )
            let issues = ContentValidator.issues(entry: entry, otherEntries: content.entries)
            guard issues.isEmpty else { throw ContentError(issues: issues) }
            character.grants = change.grants
        case .profile(let change):
            try Self.update(profile: change, character: &character, content: content)
        }
    }

    private static func check(_ amount: Int) throws {
        guard amounts.contains(amount) else {
            throw Rejection("the amount must be 0 to \(amounts.upperBound)")
        }
    }

    // MARK: - Items

    private static func index(item: UUID, character: PlayerCharacter) throws -> Int {
        guard let index = character.inventory.firstIndex(where: { $0.id == item }) else {
            throw Rejection("no such item")
        }
        return index
    }

    private static func equip(
        _ change: Equip,
        character: inout PlayerCharacter,
        content: Content,
    ) throws {
        let index = try index(item: change.item, character: character)
        if change.isEquipped, let armor = armor(character.inventory[index].item, content: content) {
            for other in character.inventory where other.isEquipped && other.id != change.item {
                guard
                    let worn = self.armor(other.item, content: content),
                    worn.category.isShield == armor.category.isShield
                else { continue }
                let name = content.entries[other.item]?.name ?? "the other one"
                throw Rejection("take off \(name) first")
            }
        }
        character.inventory[index].isEquipped = change.isEquipped
    }

    private static func armor(_ id: EntryID, content: Content) -> Armor? {
        switch content.entries[id]?.details {
        case .armor(let armor): armor
        default: nil
        }
    }

    private static func attune(
        _ change: Attune,
        character: inout PlayerCharacter,
        content: Content,
    ) throws {
        let index = try index(item: change.item, character: character)
        let entry = content.entries[character.inventory[index].item]
        if change.isAttuned {
            guard entry?.details.item?.requiresAttunement == true else {
                throw Rejection("this doesn't need attunement")
            }
            let others = character.inventory.count { $0.isAttuned && $0.id != change.item }
            guard others < 3 else { throw Rejection("you can attune to 3 items at most") }
        }
        character.inventory[index].isAttuned = change.isAttuned
    }

    // MARK: - Hit points

    private static func damage(
        _ amount: Int,
        character: inout PlayerCharacter,
        content: Content,
    ) {
        let absorbed = min(amount, character.temporaryHitPoints)
        character.temporaryHitPoints -= absorbed
        let maximum = Sheet.derive(character: character, content: content).hitPoints.maximum.total
        character.damageTaken = min(maximum, character.damageTaken + amount - absorbed)
    }

    private static func heal(
        _ amount: Int,
        character: inout PlayerCharacter,
        content: Content,
    ) {
        // Damage beyond a maximum that has since dropped doesn't count.
        let maximum = Sheet.derive(character: character, content: content).hitPoints.maximum.total
        character.damageTaken = max(0, min(maximum, character.damageTaken) - amount)
    }

    // MARK: - Actions and rests

    private static func use(
        _ change: Use,
        character: inout PlayerCharacter,
        content: Content,
    ) throws {
        let sheet = Sheet.derive(character: character, content: content)
        guard let action = sheet.actions.first(where: { $0.id == change.action }) else {
            throw Rejection("no such action")
        }
        guard action.isAvailable else {
            throw Rejection("not enough uses left for \(action.name)")
        }
        for cost in action.costs {
            character.resourcesUsed[cost.resource, default: 0] += cost.amount
        }
        if let healing = change.healing {
            try check(healing)
            heal(healing, character: &character, content: content)
        }
    }

    private static func rest(
        _ change: Rest,
        character: inout PlayerCharacter,
        content: Content,
    ) throws {
        let sheet = Sheet.derive(character: character, content: content)
        let triggers: Set<Resource.Recovery.Trigger>
        switch change.kind {
        case .short:
            guard sheet.hitPoints.current > 0 else {
                throw Rejection("you need at least 1 Hit Point to rest")
            }
            for (id, count) in change.hitDice ?? [:] {
                guard let summary = sheet.classes.first(where: { $0.id == id }) else {
                    throw Rejection("no such class")
                }
                guard (0...summary.level - summary.hitDiceUsed).contains(count) else {
                    throw Rejection("not enough Hit Point Dice left")
                }
                character.hitDiceUsed[id] = summary.hitDiceUsed + count
            }
            let healing = change.healing ?? 0
            try check(healing)
            heal(healing, character: &character, content: content)
            triggers = [.shortRest]
        case .long:
            guard sheet.hitPoints.current > 0 else {
                throw Rejection("you need at least 1 Hit Point to rest")
            }
            character.damageTaken = 0
            character.temporaryHitPoints = 0
            character.hitDiceUsed = [:]
            triggers = [.shortRest, .longRest]
        case .dawn:
            triggers = [.dawn]
        }
        // Items recover even when they're put away.
        var equipped = character
        for index in equipped.inventory.indices {
            equipped.inventory[index].isEquipped = true
            equipped.inventory[index].isAttuned = true
        }
        for resource in Sheet.derive(character: equipped, content: content).resources {
            var used = resource.used
            for recovery in resource.recovery where triggers.contains(recovery.on) {
                guard let amount = recovery.amount else {
                    used = 0
                    continue
                }
                used = max(0, used - max(0, amount.roll()))
            }
            character.resourcesUsed[resource.id] = used == 0 ? nil : used
        }
    }

    // MARK: - Profile

    private static func update(
        profile: Profile,
        character: inout PlayerCharacter,
        content: Content,
    ) throws {
        func check(_ id: EntryID, kind: Details.Kind) throws {
            guard content.entries[id]?.details.kind == kind else {
                throw Rejection("no such \(kind.rawValue)")
            }
        }
        if let name = profile.name {
            guard name.contains(where: { !$0.isWhitespace }) else {
                throw Rejection("the name can't be empty")
            }
            character.name = name
        }
        if let species = profile.species {
            try check(species, kind: .species)
            character.species = species
        }
        if let background = profile.background {
            try check(background, kind: .background)
            character.background = background
        }
        if let classes = profile.classes {
            for characterClass in classes {
                try check(characterClass.id, kind: .characterClass)
            }
            guard Set(classes.map { $0.id }).count == classes.count else {
                throw Rejection("each class can only be listed once")
            }
            guard
                classes.allSatisfy({ (1...20).contains($0.level) }),
                classes.reduce(0, { $0 + $1.level }) <= 20
            else {
                throw Rejection("levels must be 1 to 20 in total")
            }
            character.classes = classes
        }
        if let abilities = profile.baseAbilities {
            guard
                Set(abilities.keys) == Set(Ability.allCases),
                abilities.values.allSatisfy({ (1...30).contains($0) })
            else {
                throw Rejection("ability scores must be 1 to 30")
            }
            character.baseAbilities = abilities
        }
        if let copper = profile.copper {
            guard (0...1_000_000_000).contains(copper) else {
                throw Rejection("money can't be negative")
            }
            character.copper = copper
        }
        if let notes = profile.notes { character.notes = notes }
    }
}
