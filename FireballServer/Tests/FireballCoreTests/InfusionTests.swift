import Foundation
import Testing
@testable import FireballCore

/// A made-up smith, who knows runes and puts them in items.
struct InfusionTests {
    private static let pack = """
    {"schemaVersion": 1, "id": "test", "name": "Test", "entries": [
      {"id": "smith", "name": "Smith", "text": "", 
       "details": {"kind": "class", "hitDie": 8, "primaryAbilities": ["int"],
        "spellcasting": {"ability": "int", "slots": "half"}},
       "grants": [{"type": "entry", "entry": "runes", "level": 2}]},
      {"id": "runes", "name": "Runes", "text": "", "details": {"kind": "classFeature"},
       "scaling": [{"id": "most", "name": "Most", "values": {"2": "2", "6": "3"}}],
       "grants": [
        {"type": "choice", "id": "picks", "name": "Runes", "count": "5",
         "from": {"type": "entries", "kind": "classFeature", "tags": ["rune"]}},
        {"type": "modifier", "stat": "infusedItems", "operation": "add", "amount": "scale(most)"}]},
      \(rune("edge-rune", items: "edge")),
      \(rune("shell-rune", items: "shell")),
      \(rune("throw-rune", items: "throw")),
      \(rune("orb-rune", items: "orb")),
      \(rune("bolt-rune", items: "bolt")),
      \(rune("lost-rune", items: "other:gear/lost")),
      {"id": "edge", "name": "Edge", "text": "", 
       "details": {"kind": "variant", "item": {"rarity": "common", "requiresAttunement": true},
        "bases": {"kind": "weapon"}, "magicBonus": 1, "extraMagicBonus": "scale(more)"},
       "scaling": [{"id": "more", "name": "More", "values": {"5": "1"}}],
       "grants": [{"type": "resource", "id": "charges", "name": "Charges", "maximum": "3", "recovery": []},
        {"type": "action", "id": "flash", "name": "Flash", "activation": "reaction",
         "costs": [{"resource": "charges", "amount": "1"}], "save": {"ability": "con", "dc": "spellDC"}}]},
      {"id": "shell", "name": "Shell", "text": "", 
       "details": {"kind": "variant", "item": {"rarity": "common"}, "bases": {"kind": "armor"},
        "magicBonus": 1, "extraMagicBonus": "scale(more)"},
       "scaling": [{"id": "more", "name": "More", "values": {"5": "1"}}]},
      {"id": "throw", "name": "Throw", "text": "", 
       "details": {"kind": "variant", "item": {"rarity": "common"},
        "bases": {"kind": "weapon", "property": "thrown"}, "magicBonus": 1}},
      {"id": "bolt", "name": "Bolt", "text": "", 
       "details": {"kind": "variant", "item": {"rarity": "common", "requiresAttunement": true},
        "bases": {"kind": "weapon", "property": "ammunition"}, "removedProperty": "loading"}},
      {"id": "orb", "name": "Orb", "text": "", 
       "details": {"kind": "gear", "rarity": "common", "weight": 5},
       "grants": [{"type": "modifier", "stat": "armorClass", "operation": "add", "amount": "1"},
        {"type": "action", "id": "zap", "name": "Zap", "activation": "action",
         "attack": {"kind": "weapon", "range": "melee", "ability": "int"}}]}
    ]}
    """

    private static func rune(_ id: String, items: String) -> String {
        """
        {"id": "\(id)", "name": "\(id)", "text": "", "details": {"kind": "classFeature"}, "tags": ["rune"],
         "grants": [{"type": "infusion", "items": ["\(items)"]}]}
        """
    }

    private let content: Content
    private let choice = ChoiceKey(
        parent: nil,
        entry: EntryID(trusted: "runes"),
        choice: PartID(trusted: "picks"),
    )

    init() throws {
        content = Content(
            srd: ContentStore.srd,
            homebrew: [try StrictJSON.read(Pack.self, data: Data(Self.pack.utf8))],
        )
        try #require(content.problems.isEmpty, "\(content.problems)")
    }

    private func smith(level: Int = 2, carrying items: (id: String, quantity: Int)...) throws -> PlayerCharacter {
        var character = PlayerCharacter(name: "Test")
        character.classes = [.init(id: EntryID(trusted: "smith"), level: level)]
        character.baseAbilities[.int] = 16
        character.answers[choice] = ["edge-rune", "shell-rune", "throw-rune", "orb-rune", "bolt-rune"]
        for item in items {
            character.inventory.append(PlayerCharacter.InventoryItem(
                id: UUID(),
                item: EntryID(trusted: item.id),
                quantity: item.quantity,
                isEquipped: true,
                isAttuned: false,
            ))
        }
        return character
    }

    private func sheet(_ character: PlayerCharacter) -> Sheet {
        Sheet.derive(character: character, content: content)
    }

    private func infuse(
        _ character: inout PlayerCharacter,
        _ infusion: String,
        _ item: String,
        target: Int? = nil,
        base: String? = nil,
    ) throws {
        try CharacterChange.infuse(.init(
            infusion: EntryID(trusted: infusion),
            item: EntryID(trusted: item),
            target: target.map { character.inventory[$0].id },
            base: base.map { EntryID(trusted: $0) },
        )).apply(to: &character, content: content)
    }

    private func end(_ character: inout PlayerCharacter, _ item: String) throws {
        let id = try #require(character.inventory.first { $0.item?.string == item }).id
        try CharacterChange.endInfusion(.init(item: id)).apply(to: &character, content: content)
    }

    private func items(_ character: PlayerCharacter) -> [String] {
        character.inventory.map { "\($0.item?.string ?? "-") \($0.quantity)" }
    }

    @Test
    func knowsMoreThanItCanUse() throws {
        var character = try smith()
        #expect(sheet(character).infusions.count == 5)
        #expect(sheet(character).maximumInfusedItems.total == 2)
        character.classes[0].level = 6
        #expect(sheet(character).maximumInfusedItems.total == 3)
        character.classes[0].level = 1
        #expect(sheet(character).infusions.isEmpty)
        #expect(sheet(character).maximumInfusedItems.total == 0)
        #expect(sheet(character).warnings.isEmpty)
    }

    @Test
    func turnsACarriedItemIntoAMagicOneAndBack() throws {
        var character = try smith(carrying: ("srd:weapon/longsword", 1))
        let before = character
        try infuse(&character, "edge-rune", "edge", target: 0)
        let item = try #require(sheet(character).inventory.first)
        #expect(item.name == "Edge (Longsword)" && item.isEquipped && item.isAttuned)
        #expect(item.infusion?.returns?.name == "Longsword")
        #expect(sheet(character).attacks[0].toHit.parts.contains(.init(label: "Edge", amount: 1)))
        // The save DC is the smith's.
        #expect(sheet(character).actions[0].save?.dc == 13)

        character.resourcesUsed[try PartReference(string: "edge#charges")] = 2
        try end(&character, "edge")
        #expect(items(character) == ["srd:weapon/longsword 1"])
        #expect(character.inventory[0].isEquipped && !character.inventory[0].isAttuned)
        #expect(character.inventory[0].infusion == nil && character.inventory[0].base == nil)
        #expect(character.resourcesUsed == before.resourcesUsed)
    }

    @Test
    func bonusesGoByTheClassThatInfuses() throws {
        var character = try smith(level: 4, carrying: ("srd:weapon/longsword", 1), ("srd:armor/chain-mail", 1))
        try infuse(&character, "edge-rune", "edge", target: 0)
        try infuse(&character, "shell-rune", "shell", target: 0)
        character.classes.append(.init(id: EntryID(trusted: "srd:class/fighter"), level: 10))
        #expect(sheet(character).attacks[0].toHit.parts.contains(.init(label: "Edge", amount: 1)))
        #expect(sheet(character).armorClass.total == 17)
        character.classes[0].level = 5
        #expect(sheet(character).attacks[0].toHit.parts.contains(.init(label: "Edge", amount: 2)))
        #expect(sheet(character).armorClass.total == 18)
    }

    @Test
    func takesOneFromAStack() throws {
        var character = try smith(carrying: ("srd:weapon/dagger", 3))
        try infuse(&character, "throw-rune", "throw", target: 0)
        #expect(items(character) == ["srd:weapon/dagger 2", "throw 1"])
        // It moves to another one.
        try infuse(&character, "throw-rune", "throw", target: 0)
        #expect(items(character) == ["srd:weapon/dagger 2", "throw 1"])
        try end(&character, "throw")
        #expect(items(character) == ["srd:weapon/dagger 3"])
    }

    private func note(_ character: inout PlayerCharacter, _ index: Int, _ note: String) throws {
        let id = character.inventory[index].id
        try CharacterChange.updateItem(.init(item: id, quantity: nil, note: note))
            .apply(to: &character, content: content)
    }

    private func notes(_ character: PlayerCharacter) -> [String] {
        character.inventory.map { "\($0.item?.string ?? "-") \($0.quantity) \($0.note ?? "-")" }
    }

    @Test
    func aNoteStaysWithAnInfusedItem() throws {
        var character = try smith(carrying: ("srd:weapon/longsword", 1))
        try note(&character, 0, "Dad's")
        try infuse(&character, "edge-rune", "edge", target: 0)
        #expect(notes(character) == ["edge 1 Dad's"])
        try note(&character, 0, "Dad's, glowing")
        // Another infusion in the same sword.
        try infuse(&character, "edge-rune", "edge", target: 0)
        #expect(notes(character) == ["edge 1 Dad's, glowing"])
        let id = character.inventory[0].id
        try CharacterChange.lendInfused(.init(item: id, isCarriedByOther: true))
            .apply(to: &character, content: content)
        try note(&character, 0, "Bo has it")
        #expect(sheet(character).inventory[0].note == "Bo has it")
        try end(&character, "edge")
        #expect(notes(character) == ["srd:weapon/longsword 1 Bo has it"])
    }

    @Test
    func infusingAnItemTakesItOutOfItsTab() throws {
        var character = try smith(carrying: ("srd:weapon/dagger", 3))
        try CharacterChange.setInventoryTabs(.init(tabs: [.init(id: nil, name: "Bag")]))
            .apply(to: &character, content: content)
        let bag = try #require(character.inventoryTabs?.first?.id)
        func move(_ index: Int) throws {
            let id = character.inventory[index].id
            try CharacterChange.updateItem(
                .init(item: id, quantity: nil, note: nil, move: .init(tab: bag)),
            ).apply(to: &character, content: content)
        }
        try move(0)
        try infuse(&character, "throw-rune", "throw", target: 0)
        #expect(character.inventory.map { $0.tab } == [bag, nil])
        #expect(throws: CharacterChange.Rejection.self) { try move(1) }
        // It doesn't go back to the bag on its own.
        try end(&character, "throw")
        #expect(character.inventory.map { $0.quantity } == [2, 1])
        #expect(character.inventory.map { $0.tab } == [bag, nil])
    }

    @Test
    func stacksOnlyMergeWithTheSameNote() throws {
        var character = try smith(carrying: ("srd:weapon/dagger", 3))
        try note(&character, 0, "Silvered")
        try infuse(&character, "throw-rune", "throw", target: 0)
        #expect(notes(character) == ["srd:weapon/dagger 2 Silvered", "throw 1 Silvered"])
        var same = character
        try end(&same, "throw")
        #expect(notes(same) == ["srd:weapon/dagger 3 Silvered"])

        for (changed, returned) in [("Lucky", "Lucky"), ("", "-")] {
            var different = character
            try note(&different, 1, changed)
            try end(&different, "throw")
            #expect(notes(different) == [
                "srd:weapon/dagger 2 Silvered",
                "srd:weapon/dagger 1 \(returned)",
            ])
        }
        try note(&character, 0, "")
        try end(&character, "throw")
        #expect(notes(character) == ["srd:weapon/dagger 2 -", "srd:weapon/dagger 1 Silvered"])
    }

    @Test
    func anItemMadeAgainKeepsItsNote() throws {
        var character = try smith()
        try infuse(&character, "orb-rune", "orb")
        try note(&character, 0, "Blue")
        try infuse(&character, "orb-rune", "orb")
        #expect(notes(character) == ["orb 1 Blue"])
        // Someone else's is a different item each time.
        try infuse(&character, "edge-rune", "edge", base: "srd:weapon/mace")
        try note(&character, 1, "Bo's")
        try infuse(&character, "edge-rune", "edge", base: "srd:weapon/mace")
        #expect(notes(character) == ["orb 1 Blue", "edge 1 -"])
    }

    @Test
    func oneTooManyEndsTheOldest() throws {
        var character = try smith(carrying: ("srd:weapon/longsword", 1), ("srd:weapon/dagger", 1))
        try infuse(&character, "edge-rune", "edge", target: 0)
        try infuse(&character, "orb-rune", "orb")
        try infuse(&character, "throw-rune", "throw", target: 0)
        #expect(Set(items(character)) == ["srd:weapon/longsword 1", "orb 1", "throw 1"])
        try infuse(&character, "shell-rune", "shell", base: "srd:armor/shield")
        #expect(Set(items(character)) == ["srd:weapon/longsword 1", "throw 1", "shell 1"])
        // A lower limit only warns.
        character.inventory[0].infusion = .init(
            feature: EntryID(trusted: "orb-rune"),
            isOwnItem: true,
            isCarriedByOther: false,
        )
        #expect(sheet(character).warnings.contains("You can only have 2 infused items at once"))
    }

    @Test
    func rejectsWhatDoesNotFit() throws {
        var character = try smith(carrying: ("srd:weapon/longsword", 1))
        let before = character
        for (infusion, item, target, base) in [
            ("throw-rune", "throw", 0, nil),
            ("shell-rune", "shell", 0, nil),
            ("edge-rune", "edge", nil, nil),
            ("orb-rune", "orb", 0, nil),
            ("lost-rune", "orb", nil, nil),
            ("edge-rune", "orb", nil, nil),
        ] as [(String, String, Int?, String?)] {
            #expect(throws: CharacterChange.Rejection.self) {
                try infuse(&character, infusion, item, target: target, base: base)
            }
        }
        #expect(character == before)
        try infuse(&character, "edge-rune", "edge", target: 0)
        let id = character.inventory[0].id
        #expect(throws: CharacterChange.Rejection.self) {
            try CharacterChange.updateItem(.init(item: id, quantity: 2, note: nil))
                .apply(to: &character, content: content)
        }
    }

    @Test
    func aNewInfusionReplacesTheOneInTheSameItem() throws {
        var character = try smith(carrying: ("srd:weapon/dagger", 1), ("srd:weapon/dagger", 2))
        character.inventory[1].isEquipped = false
        try infuse(&character, "edge-rune", "edge", target: 0)
        try infuse(&character, "throw-rune", "throw", target: 1)
        #expect(items(character) == ["srd:weapon/dagger 2", "throw 1"])
        #expect(character.inventory[1].isEquipped && !character.inventory[1].isAttuned)
        try infuse(&character, "throw-rune", "throw", target: 1)
        #expect(items(character) == ["srd:weapon/dagger 2", "throw 1"])
        try end(&character, "throw")
        #expect(items(character) == ["srd:weapon/dagger 2", "srd:weapon/dagger 1"])
    }

    @Test
    func someoneElseCanCarryIt() throws {
        var character = try smith()
        let armorClass = sheet(character).armorClass.total
        try infuse(&character, "orb-rune", "orb")
        let id = character.inventory[0].id
        func change(_ change: CharacterChange) throws {
            try change.apply(to: &character, content: content)
        }
        try change(.equip(.init(item: id, isEquipped: true)))
        #expect(sheet(character).armorClass.total == armorClass + 1)
        #expect(sheet(character).carriedWeight == 5)

        try change(.lendInfused(.init(item: id, isCarriedByOther: true)))
        #expect(sheet(character).armorClass.total == armorClass)
        #expect(sheet(character).carriedWeight == 0)
        #expect(sheet(character).inventory[0].infusion?.isCarriedByOther == true)
        #expect(throws: CharacterChange.Rejection.self) {
            try change(.equip(.init(item: id, isEquipped: true)))
        }
        // Whoever has it would have to give it back first.
        #expect(throws: CharacterChange.Rejection.self) {
            try infuse(&character, "edge-rune", "edge", target: 0)
        }
        // It still counts, and someone else's own item goes with them.
        try infuse(&character, "edge-rune", "edge", base: "srd:weapon/mace")
        #expect(character.inventory[1].isElsewhere && !character.inventory[1].isAttuned)
        try infuse(&character, "shell-rune", "shell", base: "srd:armor/shield")
        #expect(items(character) == ["edge 1", "shell 1"])
        try end(&character, "edge")
        #expect(items(character) == ["shell 1"])
    }

    @Test
    func forgettingAnInfusionOnlyWarns() throws {
        var character = try smith(carrying: ("srd:weapon/longsword", 1))
        try infuse(&character, "edge-rune", "edge", target: 0)
        let infused = character
        try CharacterChange.answer(.init(choice: choice, answer: ["shell-rune"]))
            .apply(to: &character, content: content)
        #expect(character.inventory == infused.inventory)
        let warning = "You don't know edge-rune anymore, so end that infusion"
        #expect(sheet(character).warnings.contains(warning))
        #expect(!sheet(infused).warnings.contains(warning))
    }

    @Test
    func removesAPropertyWhileItWorks() throws {
        var character = try smith(carrying: ("srd:weapon/light-crossbow", 1))
        try infuse(&character, "bolt-rune", "bolt", target: 0)
        #expect(sheet(character).attacks[0].properties == ["Ammunition", "Two-Handed"])
        character.inventory[0].isAttuned = false
        #expect(sheet(character).attacks[0].properties.contains("Loading"))
    }

    @Test
    func anActionCanAttackWithAnotherAbility() throws {
        var character = try smith()
        try infuse(&character, "orb-rune", "orb")
        character.inventory[0].isEquipped = true
        func toHit() throws -> Sheet.Value {
            try #require(sheet(character).actions.first { $0.name == "Zap" }?.toHit)
        }
        #expect(try toHit().total == 5)
        character.baseAbilities[.str] = 18
        #expect(try toHit().total == 6)
    }

    @Test
    func keepsInfusedItemsWithoutTheirContent() throws {
        var character = try smith(carrying: ("srd:weapon/longsword", 1))
        try infuse(&character, "edge-rune", "edge", target: 0)
        let infused = character
        let without = Content(srd: ContentStore.srd)
        let sheet = Sheet.derive(character: character, content: without)
        #expect(sheet.warnings.count == 1 && sheet.isMissingContent)
        #expect(sheet.inventory.count == 1)
        try CharacterChange.answer(.init(choice: choice, answer: []))
            .apply(to: &character, content: without)
        #expect(character.inventory == infused.inventory)
        try CharacterChange.endInfusion(.init(item: character.inventory[0].id))
            .apply(to: &character, content: without)
        #expect(items(character) == ["srd:weapon/longsword 1"])
    }

    @Test
    func onlyOffersInfusionsWhoseItemsAreHere() throws {
        var character = try smith()
        func options() throws -> [String] {
            try #require(sheet(character).choices.first { $0.id == choice }).options.map { $0.value }
        }
        #expect(try options() == ["bolt-rune", "edge-rune", "orb-rune", "shell-rune", "throw-rune"])
        // One that was picked before stays.
        character.answers[choice] = ["lost-rune"]
        #expect(try options().contains("lost-rune"))
        #expect(sheet(character).isMissingContent)
    }

    @Test
    func picksKnowWhatFeatureTheyAreFrom() throws {
        let features = try sheet(smith()).features
        #expect(features.first { $0.id.string == "edge-rune" }?.parent?.string == "runes")
        #expect(features.first { $0.id.string == "runes" }?.parent == nil)
    }

    @Test
    func savesOnlyWhatIsInfused() throws {
        var character = try smith(carrying: ("srd:weapon/longsword", 1))
        #expect(!String(decoding: try StrictJSON.write(character), as: UTF8.self).contains("infusion"))
        try infuse(&character, "edge-rune", "edge", target: 0)
        let data = try StrictJSON.write(character)
        #expect(try PlayerCharacter.read(data: data) == character)
    }

    @Test
    func checksWhatInfusionsMake() throws {
        for (items, message) in [
            ("", "must not be empty"),
            (#""runes""#, "'runes' is not an item"),
            (#""nothing""#, "no entry 'nothing'"),
        ] {
            let json = """
            {"id": "x", "name": "x", "text": "", "details": {"kind": "classFeature"}, 
             "grants": [{"type": "infusion", "items": [\(items)]}]}
            """
            let entry = try StrictJSON.decode(Entry.self, data: Data(json.utf8))
            let issues = ContentValidator.issues(entry: entry, otherEntries: content.entries)
            #expect(issues.map { $0.message } == [message])
        }
    }
}
