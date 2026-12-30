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

    /// Nil clears either.
    struct SetMaximumHitPoints: Codable, Sendable {
        let modifier: Int?
        let override: Int?
    }

    /// Pays for an action.
    struct Use: Codable, Sendable {
        let action: PartReference
        /// What the player rolled, for actions that heal them.
        let healing: Int?
        /// How much to spend, for actions where that varies.
        let amount: Int?
        /// The ID of the spell slot to spend, for actions that spend one.
        let slot: String?
        /// How many spell slots to get back, by ID.
        let regained: [String: Int]?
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
        /// Nil for what the character carries.
        var tab: UUID?
    }

    /// Adds an item that's only the player's own text.
    struct AddTextItem: Codable, Sendable {
        let name: String
        /// Nil for what the character carries.
        let tab: UUID?
    }

    /// Puts one of the character's infusions in an item.
    struct Infuse: Codable, Sendable {
        /// The entry that grants the infusion.
        let infusion: EntryID
        /// What to make, out of those it can.
        let item: EntryID
        /// For a variant, the inventory item to turn into it. If it has another
        /// infusion, that one ends.
        let target: UUID?
        /// Or if it's someone else's, what kind it is.
        let base: EntryID?
    }

    struct EndInfusion: Codable, Sendable {
        let item: UUID
    }

    struct LendInfused: Codable, Sendable {
        let item: UUID
        let isCarriedByOther: Bool
    }

    /// Adds items and money together, such as a class's starting equipment.
    struct AddEquipment: Codable, Sendable {
        let items: [AddItem]
        let copper: Int
        /// The class or background it's from.
        let source: EntryID?
    }

    /// Replaces the fields that are present.
    struct UpdateItem: Codable, Sendable {
        struct Move: Codable, Sendable {
            /// Nil for what the character carries.
            let tab: UUID?
        }

        let item: UUID
        /// Only for an item that's only text.
        var name: String?
        /// Zero removes the item.
        let quantity: Int?
        /// Empty removes the note.
        let note: String?
        /// Unequips the item if it leaves what the character carries.
        var move: Move?
    }

    /// Replaces the tabs. Items in those that are gone are carried again.
    struct SetInventoryTabs: Codable, Sendable {
        struct Tab: Codable, Sendable {
            /// Nil for a new one.
            let id: UUID?
            let name: String
        }

        let tabs: [Tab]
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
        let coins: PlayerCharacter.Coins?
        let notes: String?
        /// Empty clears it.
        var backstory: String? = nil
        /// Empty clears it.
        var description: String? = nil
        var notesTab: PlayerCharacter.NotesTab? = nil
    }

    case equip(Equip)
    case attune(Attune)
    case hitPoints(HitPoints)
    case setMaximumHitPoints(SetMaximumHitPoints)
    case use(Use)
    case cast(Cast)
    case setEffect(SetEffect)
    case setSpellSlots(SetSpellSlots)
    case setResource(SetResource)
    case rest(Rest)
    case addItem(AddItem)
    case addTextItem(AddTextItem)
    case addEquipment(AddEquipment)
    case infuse(Infuse)
    case endInfusion(EndInfusion)
    case lendInfused(LendInfused)
    case updateItem(UpdateItem)
    case setInventoryTabs(SetInventoryTabs)
    case answer(Answer)
    case setGrants(SetGrants)
    case setLayout(SetLayout)
    case setAppearance(PlayerCharacter.Appearance)
    case profile(Profile)

    /// Nil if there's no change with this name.
    init?(name: String, data: Data) throws {
        switch name {
        case "equip": self = .equip(try StrictJSON.decode(Equip.self, data: data))
        case "attune": self = .attune(try StrictJSON.decode(Attune.self, data: data))
        case "hit-points": self = .hitPoints(try StrictJSON.decode(HitPoints.self, data: data))
        case "maximum-hit-points":
            self = .setMaximumHitPoints(
                try StrictJSON.decode(SetMaximumHitPoints.self, data: data),
            )
        case "use": self = .use(try StrictJSON.decode(Use.self, data: data))
        case "cast": self = .cast(try StrictJSON.decode(Cast.self, data: data))
        case "effect": self = .setEffect(try StrictJSON.decode(SetEffect.self, data: data))
        case "spell-slots":
            self = .setSpellSlots(try StrictJSON.decode(SetSpellSlots.self, data: data))
        case "resource": self = .setResource(try StrictJSON.decode(SetResource.self, data: data))
        case "rest": self = .rest(try StrictJSON.decode(Rest.self, data: data))
        case "add-item": self = .addItem(try StrictJSON.decode(AddItem.self, data: data))
        case "add-text-item":
            self = .addTextItem(try StrictJSON.decode(AddTextItem.self, data: data))
        case "add-equipment":
            self = .addEquipment(try StrictJSON.decode(AddEquipment.self, data: data))
        case "infuse": self = .infuse(try StrictJSON.decode(Infuse.self, data: data))
        case "end-infusion":
            self = .endInfusion(try StrictJSON.decode(EndInfusion.self, data: data))
        case "lend-infused":
            self = .lendInfused(try StrictJSON.decode(LendInfused.self, data: data))
        case "item": self = .updateItem(try StrictJSON.decode(UpdateItem.self, data: data))
        case "inventory-tabs":
            self = .setInventoryTabs(try StrictJSON.decode(SetInventoryTabs.self, data: data))
        case "answer": self = .answer(try StrictJSON.decode(Answer.self, data: data))
        case "grants": self = .setGrants(try StrictJSON.decode(SetGrants.self, data: data))
        case "layout": self = .setLayout(try StrictJSON.decode(SetLayout.self, data: data))
        case "appearance":
            self = .setAppearance(try StrictJSON.decode(PlayerCharacter.Appearance.self, data: data))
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
            Self.endHiddenEffects(character: &character, content: content)
        case .attune(let change):
            try Self.attune(change, character: &character, content: content)
            Self.endHiddenEffects(character: &character, content: content)
        case .hitPoints(let change):
            try Self.check(change.amount)
            switch change.kind {
            case .damage: Self.damage(change.amount, character: &character, content: content)
            case .healing: Self.heal(change.amount, character: &character, content: content)
            // They don't add up, so this replaces any the character has.
            case .temporary: character.temporaryHitPoints = change.amount
            }
        case .setMaximumHitPoints(let change):
            let modifiers = PlayerCharacter.hitPointModifiers
            let overrides = PlayerCharacter.hitPointOverrides
            guard change.modifier.map({ modifiers.contains($0) }) ?? true else {
                throw Rejection(
                    "the modifier must be \(modifiers.lowerBound) to \(modifiers.upperBound)",
                )
            }
            guard change.override.map({ overrides.contains($0) }) ?? true else {
                throw Rejection(
                    "the override must be \(overrides.lowerBound) to \(overrides.upperBound)",
                )
            }
            character.hitPointModifier = change.modifier == 0 ? nil : change.modifier
            character.hitPointOverride = change.override
        case .use(let change):
            try Self.use(change, character: &character, content: content)
        case .cast(let change):
            try Self.cast(change, character: &character, content: content)
        case .setEffect(let change):
            guard change.isActive else {
                // It might be both the character's own and from others.
                Self.set(effect: change.effect, isActive: false, character: &character)
                let applied = character.appliedEffects?.filter { $0 != change.effect } ?? []
                character.appliedEffects = applied.isEmpty ? nil : applied
                Self.endHiddenEffects(character: &character, content: content)
                return
            }
            let sheet = Sheet.derive(character: character, content: content)
            if sheet.effects.contains(where: { $0.id == change.effect && !$0.isApplied }) {
                Self.set(effect: change.effect, isActive: true, character: &character)
                return
            }
            guard content.effect(change.effect) != nil else { throw Rejection("no such effect") }
            let others = character.appliedEffects?.filter { $0 != change.effect } ?? []
            character.appliedEffects = others + [change.effect]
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
            try Self.check(tab: change.tab, character: character)
            character.inventory.append(PlayerCharacter.InventoryItem(
                id: UUID(),
                item: change.item,
                base: change.base,
                quantity: change.quantity,
                isEquipped: false,
                isAttuned: false,
                tab: change.tab,
            ))
        case .addTextItem(let change):
            try Self.check(tab: change.tab, character: character)
            character.inventory.append(PlayerCharacter.InventoryItem(
                id: UUID(),
                item: nil,
                name: try Self.textItemName(change.name),
                quantity: 1,
                isEquipped: false,
                isAttuned: false,
                tab: change.tab,
            ))
        case .addEquipment(let change):
            try Self.check(change.copper)
            for item in change.items {
                try CharacterChange.addItem(item).apply(to: &character, content: content)
            }
            character.coins = character.coins + PlayerCharacter.Coins(
                gold: change.copper / 100,
                silver: change.copper % 100 / 10,
                copper: change.copper % 10,
            )
            if let source = change.source, character.takenEquipment?.contains(source) != true {
                character.takenEquipment = (character.takenEquipment ?? []) + [source]
            }
        case .infuse(let change):
            try Self.infuse(change, character: &character, content: content)
        case .endInfusion(let change):
            let index = try Self.index(infused: change.item, character: character)
            Self.endInfusion(index: index, character: &character)
        case .lendInfused(let change):
            let index = try Self.index(infused: change.item, character: character)
            character.inventory[index].infusion?.isCarriedByOther = change.isCarriedByOther
            if change.isCarriedByOther {
                character.inventory[index].isEquipped = false
                character.inventory[index].isAttuned = false
                let item = character.inventory[index].item
                if !character.inventory.contains(where: { $0.item == item && !$0.isElsewhere }) {
                    character.activeEffects.removeAll { $0.entry == item }
                }
            }
        case .updateItem(let change):
            try Self.update(item: change, character: &character)
            if change.move != nil {
                Self.endHiddenEffects(character: &character, content: content)
            }
        case .setInventoryTabs(let change):
            try Self.setInventoryTabs(change, character: &character)
        case .answer(let change):
            character.answers[change.choice] = change.answer.isEmpty ? nil : change.answer
            Self.endHiddenEffects(character: &character, content: content)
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
            Self.endHiddenEffects(character: &character, content: content)
        case .setLayout(let change):
            character.layout = change.layout
        case .setAppearance(let appearance):
            guard appearance.issues.isEmpty else { throw ContentError(issues: appearance.issues) }
            character.appearance = appearance == PlayerCharacter.Appearance() ? nil : appearance
        case .profile(let change):
            try Self.update(profile: change, character: &character, content: content)
            Self.endHiddenEffects(character: &character, content: content)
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

    private static func update(item change: UpdateItem, character: inout PlayerCharacter) throws {
        let index = try index(item: change.item, character: character)
        var item = character.inventory[index]
        if let name = change.name {
            guard item.item == nil else {
                throw Rejection("only items that are only text can be renamed")
            }
            item.name = try textItemName(name)
        }
        if let note = change.note {
            let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
            item.note = trimmed.isEmpty ? nil : trimmed
        }
        if let quantity = change.quantity {
            try check(quantity)
            guard quantity <= 1 || item.infusion == nil else {
                throw Rejection("an infusion is only in one item")
            }
            item.quantity = quantity
        }
        if let move = change.move {
            try check(tab: move.tab, character: character)
            if move.tab != nil {
                guard item.infusion == nil else {
                    throw Rejection("infused items stay with what you carry")
                }
                item.isEquipped = false
            }
            item.tab = move.tab
        }
        if item.quantity == 0 {
            remove(itemAt: index, character: &character)
        } else {
            character.inventory[index] = item
        }
    }

    private static func textItemName(_ name: String) throws -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw Rejection("the item needs a name") }
        return name
    }

    private static func check(tab: UUID?, character: PlayerCharacter) throws {
        guard let tab else { return }
        guard character.inventoryTabs?.contains(where: { $0.id == tab }) == true else {
            throw Rejection("no such tab")
        }
    }

    private static func setInventoryTabs(
        _ change: SetInventoryTabs,
        character: inout PlayerCharacter,
    ) throws {
        let old = Set((character.inventoryTabs ?? []).map { $0.id })
        var tabs: [PlayerCharacter.InventoryTab] = []
        for tab in change.tabs {
            if let id = tab.id, !old.contains(id) { throw Rejection("no such tab") }
            let name = tab.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { throw Rejection("each tab needs a name") }
            let id = tab.id ?? UUID()
            guard !tabs.contains(where: { $0.id == id }) else {
                throw Rejection("a tab is listed twice")
            }
            tabs.append(PlayerCharacter.InventoryTab(id: id, name: name))
        }
        character.inventoryTabs = tabs.isEmpty ? nil : tabs
        let kept = Set(tabs.map { $0.id })
        for index in character.inventory.indices {
            guard let tab = character.inventory[index].tab, !kept.contains(tab) else { continue }
            character.inventory[index].tab = nil
        }
    }

    /// The next one starts with all its uses.
    @discardableResult
    private static func remove(
        itemAt index: Int,
        keepingEffects: Bool = false,
        character: inout PlayerCharacter,
    ) -> PlayerCharacter.InventoryItem {
        let item = character.inventory.remove(at: index)
        guard item.item != nil else { return item }
        let others = character.inventory.filter { $0.item == item.item }
        if others.isEmpty {
            character.resourcesUsed = character.resourcesUsed.filter { $0.key.entry != item.item }
        }
        if !keepingEffects, others.allSatisfy({ $0.isElsewhere }) {
            character.activeEffects.removeAll { $0.entry == item.item }
        }
        return item
    }

    private static func equip(
        _ change: Equip,
        character: inout PlayerCharacter,
        content: Content,
    ) throws {
        let index = try index(item: change.item, character: character)
        try checkIsHere(character.inventory[index], ifNeeded: change.isEquipped)
        if change.isEquipped, character.inventory[index].item == nil {
            throw Rejection("an item that's only text can't be equipped")
        }
        if change.isEquipped, let armor = armor(character.inventory[index], content: content) {
            for other in character.inventory where other.isEquipped && other.id != change.item {
                guard
                    let worn = self.armor(other, content: content),
                    worn.category.isShield == armor.category.isShield
                else { continue }
                let name = other.item.flatMap { content.entries[$0]?.name } ?? "the other one"
                throw Rejection("take off \(name) first")
            }
        }
        character.inventory[index].isEquipped = change.isEquipped
        if change.isEquipped { character.inventory[index].tab = nil }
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
        try checkIsHere(character.inventory[index], ifNeeded: change.isAttuned)
        let entry = character.inventory[index].item.flatMap { content.entries[$0] }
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

    private static func checkIsHere(
        _ item: PlayerCharacter.InventoryItem,
        ifNeeded isNeeded: Bool,
    ) throws {
        if isNeeded, item.isElsewhere { throw Rejection("someone else has it") }
    }

    // MARK: - Infusions

    private static func index(infused item: UUID, character: PlayerCharacter) throws -> Int {
        let index = try index(item: item, character: character)
        guard character.inventory[index].infusion != nil else {
            throw Rejection("this isn't infused")
        }
        return index
    }

    private static func infuse(
        _ change: Infuse,
        character: inout PlayerCharacter,
        content: Content,
    ) throws {
        let sheet = Sheet.derive(character: character, content: content)
        guard
            let infusion = sheet.infusions.first(where: { $0.id == change.infusion }),
            infusion.items.contains(where: { $0.id == change.item }),
            let details = content.entries[change.item]?.details
        else { throw Rejection("you don't know this infusion") }
        guard sheet.maximumInfusedItems.total > 0 else { throw Rejection("you can't infuse items yet") }

        var target = try change.target.map {
            character.inventory[try index(item: $0, character: character)]
        }
        if let target {
            try checkIsHere(target, ifNeeded: true)
            if target.item == nil { throw Rejection("an item that's only text can't be infused") }
        }
        let base = target.map { $0.infusion == nil ? $0.item : $0.base ?? $0.item } ?? change.base
        if case .variant(let variant) = details {
            guard let entry = base.flatMap({ content.entries[$0] }), variant.bases.matches(entry)
            else { throw Rejection("choose an item that this infusion works on") }
        } else if base != nil {
            throw Rejection("this infusion makes its own item")
        }

        // An item has one at a time, each is in one item, and one too many ends
        // the oldest.
        if let infused = target, infused.infusion != nil {
            let index = try index(item: infused.id, character: character)
            target = endInfusion(index: index, character: &character)
        }
        // One from a stack has the stack's note too.
        var note = target?.note
        if let index = character.inventory.firstIndex(where: {
            $0.infusion?.feature == change.infusion
        }) {
            let last = character.inventory[index]
            // An infusion that makes its own item makes the same one again.
            if base == nil, last.item == change.item { note = last.note }
            endInfusion(index: index, character: &character)
        }
        while
            character.inventory.count(where: { $0.infusion != nil }) >= sheet.maximumInfusedItems.total,
            let oldest = character.inventory.firstIndex(where: { $0.infusion != nil })
        { endInfusion(index: oldest, character: &character) }

        if let target {
            let index = try index(item: target.id, character: character)
            if character.inventory[index].quantity > 1 {
                character.inventory[index].quantity -= 1
            } else {
                character.inventory.remove(at: index)
            }
        }
        let isSomeoneElses = target == nil && base != nil
        let attuned = character.attunedItems
        character.inventory.append(PlayerCharacter.InventoryItem(
            id: UUID(),
            item: change.item,
            base: base,
            quantity: 1,
            isEquipped: target?.isEquipped ?? false,
            // The rules allow it right away.
            isAttuned: details.item?.requiresAttunement == true && !isSomeoneElses
                && attuned < sheet.maximumAttunements,
            infusion: PlayerCharacter.ActiveInfusion(
                feature: change.infusion,
                isOwnItem: target != nil,
                isCarriedByOther: isSomeoneElses,
            ),
            note: note,
        ))
    }

    /// Returns the ordinary item, if the character gets it back.
    @discardableResult
    private static func endInfusion(
        index: Int,
        character: inout PlayerCharacter,
    ) -> PlayerCharacter.InventoryItem? {
        let item = remove(itemAt: index, character: &character)
        guard item.infusion?.isOwnItem == true, let base = item.base else { return nil }
        if let stack = character.inventory.firstIndex(where: {
            $0.item == base && $0.infusion == nil && $0.isEquipped == item.isEquipped
                && $0.note == item.note && $0.tab == nil
        }) {
            character.inventory[stack].quantity += 1
            return character.inventory[stack]
        }
        let ordinary = PlayerCharacter.InventoryItem(
            id: item.id,
            item: base,
            quantity: 1,
            isEquipped: item.isEquipped,
            isAttuned: false,
            note: item.note,
        )
        character.inventory.insert(ordinary, at: index)
        return ordinary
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
        dropExcessUses(sheet: sheet, character: &character)
        var extra = 0
        for cost in action.costs {
            var amount = cost.amount
            if let maximum = cost.maximumAmount {
                amount = change.amount ?? amount
                guard (cost.amount...max(cost.amount, maximum)).contains(amount) else {
                    throw Rejection("\(cost.name) has \(maximum) uses left")
                }
            }
            extra += amount - cost.amount
            character.resourcesUsed[cost.resource, default: 0] += amount
        }
        if !action.slots.isEmpty {
            guard let slot = action.slots.first(where: { $0.id == change.slot && $0.isAvailable })
            else { throw Rejection("pick a spell slot that you have left") }
            spend(slot: slot.id, count: 1, character: &character)
            extra += slot.extra
        }
        for gain in action.regains {
            let amount = max(0, gain.amount + extra * gain.perExtra)
            let used = max(0, (character.resourcesUsed[gain.resource] ?? 0) - amount)
            character.resourcesUsed[gain.resource] = used == 0 ? nil : used
        }
        if let gain = action.regainsSlots {
            try regain(
                slots: change.regained ?? [:],
                gain: gain,
                sheet: sheet,
                character: &character,
            )
        }
        if action.consumesItem {
            guard let index = character.inventory.firstIndex(where: {
                $0.item == action.id.entry && !$0.isElsewhere
            }) else { throw Rejection("you have none left") }
            if character.inventory[index].quantity > 1 {
                character.inventory[index].quantity -= 1
            } else {
                remove(itemAt: index, keepingEffects: true, character: &character)
            }
        }
        try finish(
            actions: [action],
            effects: action.effect.map { [$0] } ?? [],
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
        dropExcessUses(sheet: sheet, character: &character)
        if let slot = casting.slot { spend(slot: slot, count: 1, character: &character) }
        for cost in casting.costs {
            character.resourcesUsed[cost.resource, default: 0] += cost.amount
        }
        let effects = Set(casting.actions.compactMap { $0.effect })
        try finish(
            actions: casting.actions,
            // Several are alternatives, which the player picks from afterward.
            effects: effects.count == 1 ? effects : [],
            healing: change.healing,
            character: &character,
            content: content,
        )
    }

    /// Uses beyond a maximum that has since dropped don't count.
    private static func dropExcessUses(sheet: Sheet, character: inout PlayerCharacter) {
        for resource in sheet.resources {
            character.resourcesUsed[resource.id] = resource.used == 0 ? nil : resource.used
        }
        for slots in sheet.spellSlots {
            if slots.isPact {
                character.pactSlotsUsed = slots.used
            } else {
                character.spellSlotsUsed[slots.level] = slots.used == 0 ? nil : slots.used
            }
        }
    }

    /// Uses slots with an ID from `Sheet.SpellSlots`, or gives them back.
    private static func spend(slot id: String, count: Int, character: inout PlayerCharacter) {
        if id == "pact" {
            character.pactSlotsUsed += count
        } else if let level = Int(id.dropFirst("slot-".count)) {
            let used = (character.spellSlotsUsed[level] ?? 0) + count
            character.spellSlotsUsed[level] = used == 0 ? nil : used
        }
    }

    private static func regain(
        slots counts: [String: Int],
        gain: Sheet.Action.SlotGain,
        sheet: Sheet,
        character: inout PlayerCharacter,
    ) throws {
        var total = 0
        for (id, count) in counts where count != 0 {
            guard
                let slots = sheet.spellSlots.first(where: { $0.id == id }),
                slots.level <= gain.maximumLevel,
                slots.isPact || !gain.isPactOnly,
                (1...max(1, slots.used)).contains(count),
                slots.used > 0
            else { throw Rejection("you can't regain those spell slots") }
            total += (gain.totalLevels == nil ? 1 : slots.level) * count
            spend(slot: id, count: -count, character: &character)
        }
        guard total > 0 else { throw Rejection("pick a spell slot to regain") }
        guard total <= gain.totalLevels ?? 1 else {
            throw Rejection("that's more spell slots than this gives back")
        }
    }

    /// Turns on effects, and heals the character.
    private static func finish(
        actions: [Sheet.Action],
        effects: Set<PartReference>,
        healing: Int?,
        character: inout PlayerCharacter,
        content: Content,
    ) throws {
        for effect in effects {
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

    /// Turns off effects that nothing can turn on or off anymore, such as those
    /// inside one that ended. Keeps those of content that isn't here.
    private static func endHiddenEffects(character: inout PlayerCharacter, content: Content) {
        let shown = Set(Sheet.derive(character: character, content: content).effects.map { $0.id })
        character.activeEffects.removeAll { id in
            guard let entry = id.entry, !shown.contains(id) else { return false }
            return entry == ActiveGrants.ownID || content.entries[entry] != nil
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
            endHiddenEffects(character: &character, content: content)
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
            equipped.inventory[index].infusion?.isCarriedByOther = false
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
            let rolls = classes.flatMap { $0.hitPoints ?? [:] }
            guard
                rolls.allSatisfy({
                    (1...20).contains($0.key) && PlayerCharacter.hitPointRolls.contains($0.value)
                })
            else {
                let range = PlayerCharacter.hitPointRolls
                throw Rejection(
                    "a level's hit points must be \(range.lowerBound) to \(range.upperBound)",
                )
            }
            character.classes = classes.map {
                var characterClass = $0
                if $0.hitPoints?.isEmpty == true { characterClass.hitPoints = nil }
                return characterClass
            }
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
        if let coins = profile.coins {
            let counts = [coins.platinum, coins.gold, coins.electrum, coins.silver, coins.copper]
            guard counts.allSatisfy({ (0...1_000_000_000).contains($0) }) else {
                throw Rejection("each kind of coin must be 0 to 1000000000")
            }
            character.coins = coins
        }
        if let notes = profile.notes { character.notes = notes }
        if let backstory = profile.backstory {
            character.backstory = backstory.isEmpty ? nil : backstory
        }
        if let description = profile.description {
            character.description = description.isEmpty ? nil : description
        }
        if let notesTab = profile.notesTab { character.notesTab = notesTab }
    }
}
