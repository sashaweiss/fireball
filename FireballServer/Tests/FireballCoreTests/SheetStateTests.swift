import Foundation
import Testing
@testable import FireballCore

/// What's saved as on, spent, or picked is on the sheet, even after the
/// character loses what it's from, and can be put back from there.
struct SheetStateTests {
    /// How a character can lose something.
    private enum Loss: String, CaseIterable {
        case unpick
        case changeClass
        case changeRace
        case changeBackground
        case lowerLevel
        case unequip
        case unattune
        case removeItem
        case removeAdjustments
        case turnOffPack
    }

    private static let level = 5

    private static func losses(_ place: Place) -> [Loss] {
        let specific: [Loss] = switch place {
        case .entry(.characterClass): [.changeClass]
        case .entry(.race): [.changeRace]
        case .entry(.background): [.changeBackground]
        case .entry(.subrace): [.unpick, .changeRace]
        case .entry(.weapon), .entry(.armor), .entry(.gear), .entry(.variant):
            [.unequip, .unattune, .removeItem]
        case .entry, .spellInBook: [.unpick, .changeClass]
        case .spellFromItem: [.unequip, .removeItem]
        case .itemInPack: [.removeItem]
        case .fromOthers: []
        case .adjustments: [.removeAdjustments]
        }
        return specific + (place.hasLevels ? [.lowerLevel] : [])
            + (place == .adjustments ? [] : [.turnOffPack])
    }

    /// An effect, uses, and a choice, with an action that spends and turns on.
    private static func grants(_ place: Place) -> String {
        let isSpell = place.kind == .spell
        let level = place.hasLevels ? #", "level": 3"# : ""
        let cost = isSpell ? "" : #", "costs": [{"resource": "uses", "amount": "1"}]"#
        let effect = """
        {"type": "effect", "id": "fx", "name": "Effect", "grants": [
           {"type": "resistance", "damageType": "fire"}]\(level)}
        """
        guard place != .fromOthers else { return effect }
        return """
        \(effect),
        {"type": "immunity", "damageType": "poison", "isSituational": true\(level)},
        {"type": "resource", "id": "uses", "name": "Uses", "maximum": "3", "recovery": []\(level)},
        {"type": "action", "id": "act", "name": "Act", "activation": "action", "effect": "fx"
         \(cost)\(level)},
        {"type": "choice", "id": "ch", "name": "Choice", "count": "1"\(level),
         "from": {"type": "options", "options": [{"id": "opt", "name": "Option", "grants": [
           {"type": "effect", "id": "inner", "name": "Inner", "grants": [
             {"type": "immunity", "damageType": "cold"}]}]}]}}
        """
    }

    /// A character with everything on and spent.
    private func world(_ place: Place) throws -> SheetWorld {
        var world = try SheetWorld(place: place, grants: Self.grants(place), level: Self.level)
        try world.settle()
        for resource in world.sheet().resources {
            try world.apply(.setResource(.init(resource: resource.id, used: resource.maximum)))
        }
        for slots in world.sheet().spellSlots {
            try world.apply(.setSpellSlots(
                .init(level: slots.level, isPact: slots.isPact, used: 1),
            ))
        }
        try world.apply(.rest(.init(
            kind: .short,
            hitDice: [world.character.classes[0].id: Self.level],
            healing: 1,
        )))
        return world
    }

    private func lose(_ loss: Loss, from world: inout SheetWorld) throws {
        func profile(
            race: String? = nil,
            background: String? = nil,
            classes: String? = nil,
        ) throws {
            try world.apply(.profile(.init(
                name: nil,
                race: race.map { EntryID(trusted: $0) },
                background: background.map { EntryID(trusted: $0) },
                classes: classes.map { [.init(id: EntryID(trusted: $0), level: Self.level)] },
                baseAbilities: nil,
                copper: nil,
                notes: nil,
            )))
        }
        let owner = world.place == .spellFromItem ? EntryID(trusted: "staff") : SheetWorld.target
        let item = world.character.inventory.first { $0.item == owner }?.id
        switch loss {
        case .unpick:
            for (choice, answer) in world.character.answers
                where answer == [SheetWorld.target.string]
            {
                try world.apply(.answer(.init(choice: choice, answer: [])))
            }
        case .changeClass: try profile(classes: "plain")
        case .changeRace: try profile(race: "plain-race")
        case .changeBackground: try profile(background: "plain-background")
        case .lowerLevel: world.character.classes[0].level = 2
        case .unequip: try world.apply(.equip(.init(item: try #require(item), isEquipped: false)))
        case .unattune: try world.apply(.attune(.init(item: try #require(item), isAttuned: false)))
        case .removeItem:
            try world.apply(.updateItem(.init(item: try #require(item), quantity: 0, note: nil)))
        case .removeAdjustments: try world.apply(.setGrants(.init(grants: [])))
        case .turnOffPack: break
        }
    }

    @Test(arguments: Place.all)
    func everythingSavedShows(place: Place) throws {
        let world = try world(place)
        let sheet = world.sheet()
        #expect(world.character.hiddenState(sheet: sheet, content: world.content) == [])
    }

    /// These stay saved, and come back if the character gets the thing again.
    /// Until then, nothing says so.
    ///
    /// - Uses that are spent. A rest doesn't restore them while they're gone.
    /// - Hit Dice and spell slots that are spent, from levels that are gone.
    /// - Picks. Keeping those is on purpose.
    private static func hiddenKinds(_ place: Place, _ loss: Loss) -> Set<SavedState.Kind> {
        switch (place, loss) {
        // What has a name is in a warning.
        case (.entry(.characterClass), .turnOffPack): return [.slotsSpent]
        case (_, .turnOffPack), (.spellFromItem, _), (.spellInBook, .unpick), (.itemInPack, _):
            return []
        case (.spellInBook, _): return [.pick, .slotsSpent, .hitDiceSpent]
        default: break
        }
        return switch loss {
        case .changeClass: [.usesSpent, .pick, .slotsSpent, .hitDiceSpent]
        case .lowerLevel: [.usesSpent, .pick, .slotsSpent]
        // The next one is new.
        case .removeItem: [.pick]
        case .unpick, .changeRace, .changeBackground, .unequip, .unattune, .removeAdjustments,
             .turnOffPack:
            [.usesSpent, .pick]
        }
    }

    @Test(arguments: Place.all)
    func lossesHideOnlyWhatIsKnown(place: Place) throws {
        for loss in Self.losses(place) {
            var world = try world(place)
            try lose(loss, from: &world)
            let content = loss == .turnOffPack ? world.contentWithoutTarget : world.content
            var character = world.character
            let sheet = Sheet.derive(character: character, content: content)
            let hidden = character.hiddenState(sheet: sheet, content: content)
            let kinds = Set(hidden.map { $0.kind })
            #expect(kinds == Self.hiddenKinds(place, loss), "\(loss.rawValue)")

            // It doesn't do anything meanwhile.
            character.remove(hidden)
            let clean = Sheet.derive(character: character, content: content)
            #expect(try clean.text == sheet.text, "\(loss.rawValue)")
        }
    }

    /// Whatever gave them, unless the player removed that. They still work.
    @Test(arguments: Place.all)
    func effectsOutlastLosses(place: Place) throws {
        for loss in Self.losses(place) where loss != .turnOffPack {
            var world = try world(place)
            let isOn = Set(world.character.activeEffects.map { $0.string })
            #expect(!isOn.isEmpty)
            try lose(loss, from: &world)
            var sheet = world.sheet()
            let shown = sheet.effects.filter { $0.isActive }.map { $0.id.string }
            let isRemoved = loss == .removeAdjustments
                || loss == .removeItem && place != .spellFromItem
            #expect(shown.sorted() == (isRemoved ? [] : isOn.sorted()), "\(loss.rawValue)")
            guard !isRemoved else { continue }
            #expect(sheet.resistances.contains(.fire))
            #expect(sheet.immunities.contains(.cold) == isOn.contains { $0.hasSuffix("#inner") })
            let isSituationalOn = isOn.contains { $0.hasSuffix("#situational") }
            #expect(sheet.immunities.contains(.poison) == isSituationalOn)

            for effect in sheet.effects where effect.isActive {
                try world.apply(.setEffect(.init(effect: effect.id, isActive: false)))
            }
            sheet = world.sheet()
            #expect(!sheet.effects.contains { $0.isActive } && sheet.resistances.isEmpty)
            #expect(world.character.activeEffects.isEmpty)
        }
    }

    /// Ones inside it, and ones that it leads to.
    @Test
    func endingAnEffectEndsTheOnesInside() throws {
        let grants = Nesting.effectInEffect.wrap(#"{"type": "immunity", "damageType": "cold"}"#)
        var world = try SheetWorld(place: .entry(.feat), grants: grants)
        try world.settle()
        let outer = try PartReference(string: "target#fx")
        #expect(world.sheet().immunities == [.cold])
        // The inner one first, which has to wait.
        world.character.activeEffects.reverse()
        try lose(.unpick, from: &world)
        #expect(world.sheet().effects.map { $0.name } == ["Effect fx", "Effect fx-2"])
        #expect(world.sheet().immunities == [.cold])
        try world.apply(.setEffect(.init(effect: outer, isActive: false)))
        #expect(world.character.activeEffects.isEmpty && world.sheet().effects.isEmpty)
    }

    @Test(arguments: [1, 2])
    func consumedItemsTurnOnTheirEffect(quantity: Int) throws {
        var world = try SheetWorld(place: .itemInPack, grants: """
        {"type": "effect", "id": "fx", "name": "Effect", "grants": [
           {"type": "resistance", "damageType": "fire"}]},
        {"type": "action", "id": "drink", "name": "Drink", "activation": "action",
         "effect": "fx", "consumesItem": true}
        """)
        world.character.inventory[2].quantity = quantity
        let drink = try PartReference(string: "target#drink")
        try world.apply(.use(
            .init(action: drink, healing: nil, amount: nil, slot: nil, regained: nil),
        ))
        let sheet = world.sheet()
        #expect(sheet.inventory.count == quantity + 1)
        #expect(sheet.effects.map { $0.isActive } == [true] && sheet.resistances == [.fire])
        let id = try #require(sheet.effects.first).id
        let effect = CharacterChange.SetEffect(effect: id, isActive: false)
        try world.apply(.setEffect(effect))
        #expect(world.sheet().resistances.isEmpty && world.character.activeEffects.isEmpty)
    }

    @Test
    func newItemsComeWithAllTheirUses() throws {
        var world = try world(.entry(.gear))
        world.character.add(item: "target", isAttuned: true)
        try lose(.removeItem, from: &world)
        #expect(world.sheet().resources.map { $0.used } == [3], "they share uses")
        try lose(.removeItem, from: &world)
        world.character.add(item: "target", isAttuned: true)
        #expect(world.sheet().resources.map { $0.used } == [0])
    }

    /// Someone else has the item, so its effect isn't on the character.
    @Test(arguments: [false, true])
    func lendingAnItemEndsItsEffect(hasAnother: Bool) throws {
        let effect = #"{"type": "effect", "id": "fx", "name": "Effect", "grants": []}"#
        var world = try SheetWorld(place: .entry(.gear), grants: effect)
        world.character.inventory[2].infusion = .init(
            feature: EntryID(trusted: "extra"),
            isOwnItem: true,
            isCarriedByOther: false,
        )
        try world.settle()
        let item = world.character.inventory[2].id
        if hasAnother { world.character.add(item: "target", isAttuned: true) }
        try world.apply(.lendInfused(.init(item: item, isCarriedByOther: true)))
        #expect(world.sheet().effects.contains { $0.isActive } == hasAnother)
        #expect(world.character.activeEffects.isEmpty == !hasAnother)
    }

    @Test(arguments: Place.all)
    func everythingCanBeUndone(place: Place) throws {
        var world = try SheetWorld(place: place, grants: Self.grants(place), level: Self.level)
        if place != .fromOthers {
            for choice in world.sheet().choices where choice.source.id == SheetWorld.target {
                try world.apply(.answer(.init(choice: choice.id, answer: ["opt"])))
            }
        }
        var exerciser = SheetExerciser(character: world.character, content: world.content)
        exerciser.run()
        #expect(exerciser.count > 0 && exerciser.problems == [])
    }
}
