import Foundation
import Testing
@testable import FireballCore

/// Rules the example Fighter doesn't reach, using small made-up entries.
struct SheetRuleTests {
    private func content(_ entries: String...) throws -> Content {
        let json = #"{"schemaVersion": 1, "id": "test", "name": "Test", "entries": [\#(entries.joined(separator: ","))]}"#
        let content = Content(
            srd: ContentStore.srd,
            homebrew: [try StrictJSON.read(Pack.self, data: Data(json.utf8))],
        )
        try #require(content.problems.isEmpty, "\(content.problems)")
        return content
    }

    private func entry(_ id: String, _ details: String, grants: String = "") -> String {
        """
        {"id": "\(id)", "name": "\(id)", "text": "", "details": \(details), "grants": [\(grants)],
         "isFullyAutomated": true}
        """
    }

    private func grant(_ json: String) throws -> LeveledGrant {
        try StrictJSON.decode(LeveledGrant.self, data: Data(json.utf8))
    }

    private func item(_ id: String, isAttuned: Bool = false) -> PlayerCharacter.InventoryItem {
        .init(
            id: UUID(),
            item: EntryID(trusted: id),
            quantity: 1,
            isEquipped: true,
            isAttuned: isAttuned,
        )
    }

    private func armor(_ id: String, _ category: String, _ armorClass: Int, magic: Int = 0) -> String {
        entry(id, """
        {"kind": "armor", "item": {"requiresAttunement": \(magic > 1)}, "category": "\(category)",
         "armorClass": \(armorClass), "magicBonus": \(magic)}
        """)
    }

    @Test
    func increasesStopAtTheirMaximum() throws {
        let content = try content()
        var fighter = try exampleFighter()
        fighter.classes[0].level = 4
        let improvement = "srd:feature/fighter-ability-score-improvement#level-4"
        fighter.answers[try ChoiceKey(string: improvement)] = ["level-4-scores"]
        fighter.answers[try ChoiceKey(string: improvement + "-increases")] = ["str", "str"]
        fighter.baseAbilities[.str] = 19
        #expect(Sheet.derive(character: fighter, content: content).abilities[0].score.total == 20)
        // A higher score isn't lowered.
        fighter.baseAbilities[.str] = 22
        #expect(Sheet.derive(character: fighter, content: content).abilities[0].score.total == 22)
        fighter.grants = [try grant("""
        {"type": "modifier", "stat": "abilityScore.str", "operation": "add", "amount": "4", "maximum": 25}
        """)]
        #expect(Sheet.derive(character: fighter, content: content).abilities[0].score.total == 25)
    }

    @Test
    func settingReplacesOtherChanges() throws {
        let content = try content()
        var fighter = try exampleFighter()
        fighter.baseAbilities[.str] = 18
        func strength(_ changes: (operation: String, amount: String)...) throws -> Int {
            fighter.grants = try changes.map { try grant("""
            {"type": "modifier", "stat": "abilityScore.str", "operation": "\($0.operation)",
             "amount": "\($0.amount)"}
            """) }
            return Sheet.derive(character: fighter, content: content).abilities[0].score.total
        }
        #expect(try strength(("add", "-4")) == 14)
        #expect(try strength(("set", "8"), ("add", "2"), ("atLeast", "19")) == 8)
        #expect(try strength(("set", "8"), ("set", "10"), ("set", "6")) == 10)
    }

    @Test
    func effectsCanComeFromOthers() throws {
        let content = try content()
        var cleric = try exampleFighter()
        cleric.classes = [.init(id: EntryID(trusted: "srd:class/cleric"), level: 1)]
        cleric.answers = [:]
        cleric.grants = [try grant(#"{"type": "entry", "entry": "srd:spell/bane"}"#)]
        func sheet() -> Sheet { Sheet.derive(character: cleric, content: content) }
        let bane = try PartReference(string: "srd:spell/bane#bane-effect")
        // Casting it doesn't affect the caster.
        #expect(sheet().spells.contains { $0.id == bane.entry })
        #expect(!sheet().effects.contains { $0.id == bane })
        try CharacterChange.cast(.init(spell: #require(bane.entry), casting: "slot-1", healing: nil))
            .apply(to: &cleric, content: content)
        #expect(!sheet().effects.contains { $0.isActive } && cleric.activeEffects.isEmpty)

        func set(_ effect: PartReference, isActive: Bool) throws {
            try CharacterChange.setEffect(.init(effect: effect, isActive: isActive))
                .apply(to: &cleric, content: content)
        }
        let exhaustion = try PartReference(string: "srd:rule/exhaustion#level-2")
        let speed = sheet().speed.total
        try set(bane, isActive: true)
        try set(exhaustion, isActive: true)
        #expect(sheet().effects.filter { $0.isApplied }.map { $0.id } == [bane, exhaustion])
        #expect(sheet().abilities[0].saveMode.bonus?.string == "-1d4")
        #expect(sheet().speed.total == speed / 2)
        try CharacterChange.rest(.init(kind: .long, hitDice: nil, healing: nil))
            .apply(to: &cleric, content: content)
        #expect(cleric.appliedEffects == [exhaustion])
        try set(exhaustion, isActive: false)
        #expect(cleric.appliedEffects == nil && sheet().speed.total == speed)
        let missing = try PartReference(string: "srd:spell/bane#nothing")
        #expect(throws: CharacterChange.Rejection.self) { try set(missing, isActive: true) }
    }

    @Test
    func formulasCanUseEachSpeed() throws {
        let content = try content()
        var fighter = try exampleFighter()
        func speeds(_ changes: (movement: String, operation: String, amount: String)...) throws -> [Int] {
            fighter.grants = try changes.map { try grant("""
            {"type": "modifier", "stat": "speed.\($0.movement)", "operation": "\($0.operation)",
             "amount": "\($0.amount)"}
            """) }
            let sheet = Sheet.derive(character: fighter, content: content)
            return [sheet.speed.total] + sheet.otherSpeeds.map { $0.feet.total }
        }
        fighter.race = nil
        #expect(try speeds(("fly", "atLeast", "60"), ("swim", "atLeast", "half(speed(fly))")) == [30, 60, 30])
        #expect(try speeds(("walk", "set", "0"), ("walk", "add", "10"), ("fly", "atLeast", "20")) == [0, 20])
        // Referring to itself doesn't repeat.
        #expect(try speeds(("fly", "atLeast", "20"), ("fly", "add", "speed(fly)")) == [30, 40])
        #expect(throws: (any Error).self) { try Formula(string: "speed(hop)") }
    }

    @Test
    func magicArmorNeedsAttunement() throws {
        let content = try content(armor("plate", "heavy", 18, magic: 2), armor("shield", "shield", 2, magic: 3))
        var fighter = try exampleFighter()
        fighter.answers = [:]
        fighter.inventory = [item("plate"), item("shield")]
        #expect(Sheet.derive(character: fighter, content: content).armorClass.total == 20)
        fighter.inventory = [item("plate", isAttuned: true), item("shield", isAttuned: true)]
        #expect(Sheet.derive(character: fighter, content: content).armorClass.total == 25)
    }

    @Test
    func theBestShieldCounts() throws {
        let content = try content(armor("better", "shield", 2, magic: 1))
        var fighter = try exampleFighter()
        fighter.answers = [:]
        fighter.inventory = [item("srd:armor/shield"), item("better")]
        let sheet = Sheet.derive(character: fighter, content: content)
        #expect(sheet.armorClass.total == 14)
        #expect(sheet.warnings == ["You can only use one shield at a time"])
    }

    @Test
    func cantripsGoByCharacterLevel() throws {
        let content = try content(
            entry(
                "wizard",
                #"{"kind": "class", "hitDie": 6, "primaryAbilities": ["int"], "spellcasting": {"ability": "int", "slots": "full"}}"#,
                grants: #"{"type": "entry", "entry": "bolt"}"#,
            ),
            """
            {"id": "bolt", "name": "Bolt", "text": "", "isFullyAutomated": true,
             "details": {"kind": "spell", "level": 0, "school": "evocation", "castingTime": "", "range": "", "duration": ""},
             "scaling": [{"id": "dice", "name": "Dice", "values": {"1": "1d10", "5": "2d10"}}],
             "grants": [{"type": "action", "id": "a", "name": "Bolt", "activation": "action",
                         "attack": {"kind": "spell", "range": "ranged"},
                         "damage": [{"amount": "scale(dice)", "type": "fire"}]}]}
            """,
        )
        var character = try exampleFighter()
        character.classes = [
            .init(id: EntryID(trusted: "srd:class/fighter"), level: 2),
            .init(id: EntryID(trusted: "wizard"), level: 3),
        ]
        character.baseAbilities[.int] = 16
        let sheet = Sheet.derive(character: character, content: content)
        #expect(sheet.actions.isEmpty == false && !sheet.actions.contains { $0.name == "Bolt" })
        #expect(sheet.spells.map { $0.castings.map { $0.id } } == [["free"]])
        let action = sheet.spells[0].castings[0].actions[0]
        #expect(action.damage[0].amount.string == "2d10")
        #expect(action.toHit?.total == 6)
    }

    @Test
    func classModifiersAreForItsOwnSpells() throws {
        let caster = #"{"kind": "class", "hitDie": 6, "primaryAbilities": [], "spellcasting": {"ability": "cha", "slots": "full"}}"#
        let content = try content(
            entry("a", caster, grants: """
            {"type": "entry", "entry": "srd:spell/acid-splash"},
            {"type": "modifier", "stat": "spellSaveDC", "operation": "add", "amount": "1"}
            """),
            entry("b", caster, grants: #"{"type": "entry", "entry": "srd:spell/burning-hands"}"#),
        )
        var character = PlayerCharacter(name: "Test")
        character.classes = ["a", "b"].map { .init(id: EntryID(trusted: $0), level: 1) }
        let spells = Sheet.derive(character: character, content: content).spells
        #expect(spells.map { $0.castings.first?.actions.first?.save?.dc } == [11, 10])
    }

    @Test
    func featsCountOnce() throws {
        let content = try content(
            entry(
                "extra",
                #"{"kind": "race", "sizes": ["medium"], "speed": 30}"#,
                grants: #"{"type": "entry", "entry": "srd:feature/defense"}"#,
            ),
            entry(
                "again",
                #"{"kind": "feat", "isRepeatable": true}"#,
                grants: #"{"type": "modifier", "stat": "speed.walk", "operation": "add", "amount": "5"}"#,
            ),
            entry("picks", #"{"kind": "feature"}"#, grants: ["a", "b"].map {
                #"{"type": "choice", "id": "\#($0)", "name": "\#($0)", "count": "1", "from": {"type": "entries", "kind": "feat"}}"#
            }.joined(separator: ",")),
        )
        var fighter = try exampleFighter()
        fighter.race = EntryID(trusted: "extra")
        let sheet = Sheet.derive(character: fighter, content: content)
        #expect(sheet.armorClass.total == 19)
        #expect(sheet.warnings.isEmpty)
        #expect(sheet.notices == ["You have Defense from both Fighting Style and extra"])

        fighter = try exampleFighter()
        fighter.grants = [try grant(#"{"type": "entry", "entry": "picks"}"#)]
        for choice in ["a", "b"] {
            fighter.answers[try ChoiceKey(string: "picks#\(choice)")] = ["again"]
        }
        #expect(Sheet.derive(character: fighter, content: content).speed.total == 35)
    }

    @Test
    func sharedFeaturesGoByTheHighestLevel() throws {
        let shared = #"{"type": "entry", "entry": "shared"}"#
        let details = #"{"kind": "class", "hitDie": 6, "primaryAbilities": []}"#
        let content = try content(
            entry("a", details, grants: shared),
            entry("b", details, grants: shared),
            entry("shared", #"{"kind": "feature"}"#, grants: """
            {"type": "modifier", "stat": "speed.walk", "operation": "add", "amount": "10", "level": 3}
            """),
        )
        var character = PlayerCharacter(name: "Test")
        character.classes = [
            .init(id: EntryID(trusted: "a"), level: 1),
            .init(id: EntryID(trusted: "b"), level: 5),
        ]
        #expect(Sheet.derive(character: character, content: content).speed.total == 40)
    }

    @Test
    func everyLevelGivesAHitPoint() throws {
        var character = try exampleFighter()
        character.race = nil
        character.background = nil
        character.classes[0].level = 5
        character.baseAbilities[.con] = 1
        // 10 - 5, then 6 - 5 for four levels.
        #expect(Sheet.derive(character: character, content: try content()).hitPoints.maximum.total == 9)
    }

    @Test
    func darkvisionBonusesStackOnTheBest() throws {
        var fighter = try exampleFighter()
        fighter.grants = [try grant(
            #"{"type": "modifier", "stat": "sense.darkvision", "operation": "add", "amount": "60"}"#,
        )]
        #expect(Sheet.derive(character: fighter, content: try content()).senses.map { $0.feet.total } == [120])
    }

    /// Items recharge while put away, by the amount rolled.
    @Test
    func restsRecoverRandomAmounts() throws {
        let content = try content(entry("wand", #"{"kind": "gear"}"#, grants: """
        {"type": "resource", "id": "charges", "name": "Charges", "maximum": "7",
         "recovery": [{"on": "dawn", "amount": "1d6 + 1"}]}
        """))
        let charges = PartReference(entry: EntryID(trusted: "wand"), part: try PartID(string: "charges"))
        var fighter = try exampleFighter()
        fighter.inventory = [item("wand")]
        fighter.resourcesUsed[charges] = 7
        let sheet = Sheet.derive(character: fighter, content: content)
        #expect(sheet.resources.first { $0.id == charges }?.recovery[0].amount?.string == "1d6 + 1")
        fighter.inventory[0].isEquipped = false
        let change = try #require(try CharacterChange(name: "rest", data: Data("""
        {"kind": "dawn"}
        """.utf8)))
        try change.apply(to: &fighter, content: content)
        #expect((0...5).contains(fighter.resourcesUsed[charges] ?? 0))
    }
}
