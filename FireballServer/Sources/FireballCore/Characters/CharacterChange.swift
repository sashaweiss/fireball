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
        /// How much to spend, for actions where that varies.
        let amount: Int?
    }

    struct Cast: Codable, Sendable {
        let spell: EntryID
        /// The ID of a `Sheet.Spell.Casting`.
        let casting: String
        let healing: Int?
    }

    struct SetEffect: Codable, Sendable {
        /// One of the character's own, or any other to put on them.
        let effect: PartReference
        let isActive: Bool
    }

    struct SetSpellSlots: Codable, Sendable {
        let level: Int
        let isPact: Bool
        let used: Int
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
            case initiative
        }

        let kind: Kind
        /// Hit Dice spent during a short rest, by class.
        let hitDice: [EntryID: Int]?
        /// What the player rolled with them.
        let healing: Int?
    }

    struct AddItem: Codable, Sendable {
        let item: EntryID
        /// What a variant is a version of.
        let base: EntryID?
        let quantity: Int
    }

    /// Adds items and money together, such as a class's starting equipment.
    struct AddEquipment: Codable, Sendable {
        let items: [AddItem]
        let copper: Int
        /// The class or background it's from.
        let source: EntryID?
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

    struct SetLayout: Codable, Sendable {
        /// Nil goes back to the usual layout.
        let layout: SheetLayout?
    }

    /// Replaces the fields that are present.
    struct Profile: Codable, Sendable {
        let name: String?
        let race: EntryID?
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
    case cast(Cast)
    case setEffect(SetEffect)
    case setSpellSlots(SetSpellSlots)
    case setResource(SetResource)
    case rest(Rest)
    case addItem(AddItem)
    case addEquipment(AddEquipment)
    case setQuantity(SetQuantity)
    case answer(Answer)
    case setGrants(SetGrants)
    case setLayout(SetLayout)
    case profile(Profile)

    /// Nil if there's no change with this name.
    init?(name: String, data: Data) throws {
        switch name {
        case "equip": self = .equip(try StrictJSON.decode(Equip.self, data: data))
        case "attune": self = .attune(try StrictJSON.decode(Attune.self, data: data))
        case "hit-points": self = .hitPoints(try StrictJSON.decode(HitPoints.self, data: data))
        case "use": self = .use(try StrictJSON.decode(Use.self, data: data))
        case "cast": self = .cast(try StrictJSON.decode(Cast.self, data: data))
        case "effect": self = .setEffect(try StrictJSON.decode(SetEffect.self, data: data))
        case "spell-slots":
            self = .setSpellSlots(try StrictJSON.decode(SetSpellSlots.self, data: data))
        case "resource": self = .setResource(try StrictJSON.decode(SetResource.self, data: data))
        case "rest": self = .rest(try StrictJSON.decode(Rest.self, data: data))
        case "add-item": self = .addItem(try StrictJSON.decode(AddItem.self, data: data))
        case "add-equipment":
            self = .addEquipment(try StrictJSON.decode(AddEquipment.self, data: data))
        case "quantity": self = .setQuantity(try StrictJSON.decode(SetQuantity.self, data: data))
        case "answer": self = .answer(try StrictJSON.decode(Answer.self, data: data))
        case "grants": self = .setGrants(try StrictJSON.decode(SetGrants.self, data: data))
        case "layout": self = .setLayout(try StrictJSON.decode(SetLayout.self, data: data))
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
        case .cast(let change):
            try Self.cast(change, character: &character, content: content)
        case .setEffect(let change):
            let sheet = Sheet.derive(character: character, content: content)
            if sheet.effects.contains(where: { $0.id == change.effect && !$0.isApplied }) {
                Self.set(effect: change.effect, isActive: change.isActive, character: &character)
                return
            }
            guard !change.isActive || content.effect(change.effect) != nil else {
                throw Rejection("no such effect")
            }
            var applied = character.appliedEffects ?? []
            applied.removeAll { $0 == change.effect }
            if change.isActive { applied.append(change.effect) }
            character.appliedEffects = applied.isEmpty ? nil : applied
        case .setSpellSlots(let change):
            let sheet = Sheet.derive(character: character, content: content)
            let slots = sheet.spellSlots.first {
                $0.isPact == change.isPact && $0.level == change.level
            }
            guard let slots, (0...slots.maximum).contains(change.used) else {
                throw Rejection("no such spell slots")
            }
            if slots.isPact {
                character.pactSlotsUsed = change.used
            } else {
                character.spellSlotsUsed[slots.level] = change.used == 0 ? nil : change.used
            }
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
            guard let details = content.entries[change.item]?.details, details.item != nil else {
                throw Rejection("no such item")
            }
            if case .variant(let variant) = details {
                guard
                    let base = change.base.flatMap({ content.entries[$0] }),
                    variant.bases.matches(base)
                else { throw Rejection("choose which kind of item it is") }
            } else if change.base != nil {
                throw Rejection("this item only comes in one kind")
            }
            guard (1...Self.amounts.upperBound).contains(change.quantity) else {
                throw Rejection("the quantity must be at least 1")
            }
            character.inventory.append(PlayerCharacter.InventoryItem(
                id: UUID(),
                item: change.item,
                base: change.base,
                quantity: change.quantity,
                isEquipped: false,
                isAttuned: false,
            ))
        case .addEquipment(let change):
            try Self.check(change.copper)
            for item in change.items {
                try CharacterChange.addItem(item).apply(to: &character, content: content)
            }
            character.copper += change.copper
            if let source = change.source, character.takenEquipment?.contains(source) != true {
                character.takenEquipment = (character.takenEquipment ?? []) + [source]
            }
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
            // Those the character already has might refer to deleted content.
            let known = change.grants.indices
                .filter { character.grants.contains(change.grants[$0]) }
                .map { "grants[\($0)]" }
            let issues = ContentValidator.issues(entry: entry, otherEntries: content.entries)
                .filter { issue in !known.contains { issue.path.hasPrefix($0) } }
            guard issues.isEmpty else { throw ContentError(issues: issues) }
            character.grants = change.grants
        case .setLayout(let change):
            character.layout = change.layout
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
        if change.isEquipped, let armor = armor(character.inventory[index], content: content) {
            for other in character.inventory where other.isEquipped && other.id != change.item {
                guard
                    let worn = self.armor(other, content: content),
                    worn.category.isShield == armor.category.isShield
                else { continue }
                let name = content.entries[other.item]?.name ?? "the other one"
                throw Rejection("take off \(name) first")
            }
        }
        character.inventory[index].isEquipped = change.isEquipped
    }

    private static func armor(
        _ item: PlayerCharacter.InventoryItem,
        content: Content,
    ) -> Armor? {
        switch CarriedItem(item: item, content: content)?.details {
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
            let maximum = Sheet.derive(character: character, content: content).maximumAttunements
            guard others < maximum else {
                throw Rejection("you can attune to \(maximum) items at most")
            }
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
            var amount = cost.amount
            if let maximum = cost.maximumAmount {
                amount = change.amount ?? amount
                guard (cost.amount...max(cost.amount, maximum)).contains(amount) else {
                    throw Rejection("\(cost.name) has \(maximum) uses left")
                }
            }
            character.resourcesUsed[cost.resource, default: 0] += amount
        }
        if action.consumesItem {
            guard let index = character.inventory.firstIndex(where: {
                $0.item == action.id.entry
            }) else { throw Rejection("you have none left") }
            if character.inventory[index].quantity > 1 {
                character.inventory[index].quantity -= 1
            } else {
                character.inventory.remove(at: index)
            }
        }
        try finish(
            actions: [action],
            healing: change.healing,
            character: &character,
            content: content,
        )
    }

    private static func cast(
        _ change: Cast,
        character: inout PlayerCharacter,
        content: Content,
    ) throws {
        let sheet = Sheet.derive(character: character, content: content)
        guard
            let spell = sheet.spells.first(where: { $0.id == change.spell }),
            let casting = spell.castings.first(where: { $0.id == change.casting })
        else {
            throw Rejection("no such spell")
        }
        guard casting.isAvailable else { throw Rejection("no uses left for \(casting.name)") }
        switch casting.id {
        case "free", "ritual": break
        case "pact": character.pactSlotsUsed += 1
        case "slot-\(casting.level)": character.spellSlotsUsed[casting.level, default: 0] += 1
        default:
            for cost in casting.costs {
                character.resourcesUsed[cost.resource, default: 0] += cost.amount
            }
        }
        try finish(
            actions: casting.actions,
            healing: change.healing,
            character: &character,
            content: content,
        )
    }

    /// Turns on the actions' effects, and heals the character.
    private static func finish(
        actions: [Sheet.Action],
        healing: Int?,
        character: inout PlayerCharacter,
        content: Content,
    ) throws {
        for effect in actions.compactMap({ $0.effect }) {
            set(effect: effect, isActive: true, character: &character)
        }
        guard let healing else { return }
        try check(healing)
        if actions.contains(where: { $0.healing?.isTemporary == true }) {
            character.temporaryHitPoints = max(character.temporaryHitPoints, healing)
        } else {
            heal(healing, character: &character, content: content)
        }
    }

    private static func set(
        effect: PartReference,
        isActive: Bool,
        character: inout PlayerCharacter,
    ) {
        character.activeEffects.removeAll { $0 == effect }
        if isActive { character.activeEffects.append(effect) }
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
            for (id, count) in change.hitDice ?? [:] {
                guard let summary = sheet.classes.first(where: { $0.id == id }) else {
                    throw Rejection("no such class")
                }
                guard (0...summary.level - summary.hitDiceUsed).contains(count) else {
                    throw Rejection("not enough Hit Dice left")
                }
                character.hitDiceUsed[id] = summary.hitDiceUsed + count
            }
            let healing = change.healing ?? 0
            try check(healing)
            heal(healing, character: &character, content: content)
            character.pactSlotsUsed = 0
            triggers = [.shortRest]
        case .long:
            guard sheet.hitPoints.current > 0 else {
                throw Rejection("you need at least 1 hit point to rest")
            }
            character.damageTaken = 0
            character.temporaryHitPoints = 0
            recoverHitDice(classes: sheet.classes, character: &character)
            character.spellSlotsUsed = [:]
            character.pactSlotsUsed = 0
            let lasting = Set(sheet.effects.filter { $0.outlastsRest }.map { $0.id })
            character.activeEffects.removeAll { !lasting.contains($0) }
            character.appliedEffects?.removeAll { !lasting.contains($0) }
            triggers = [.shortRest, .longRest]
        case .dawn:
            triggers = [.dawn]
        case .initiative:
            triggers = [.initiative]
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

    /// Gives back half of the character's Hit Dice, at least one, starting with
    /// the largest.
    private static func recoverHitDice(
        classes: [Sheet.ClassSummary],
        character: inout PlayerCharacter,
    ) {
        var recovered = max(1, character.level / 2)
        for summary in classes.sorted(by: { $0.hitDie > $1.hitDie }) {
            let amount = min(recovered, summary.hitDiceUsed)
            recovered -= amount
            let used = summary.hitDiceUsed - amount
            character.hitDiceUsed[summary.id] = used == 0 ? nil : used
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
        if let race = profile.race {
            try check(race, kind: .race)
            character.race = race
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
