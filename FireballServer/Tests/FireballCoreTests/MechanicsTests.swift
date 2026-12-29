import Foundation
import Testing
@testable import FireballCore

/// Mechanics that classes, spells, and magic items need, using small made-up
/// entries.
struct MechanicsTests {
    private let content: Content

    init() throws {
        let entries = """
        {"id": "mage", "name": "Mage", "text": "", 
         "details": {"kind": "class", "hitDie": 6, "primaryAbilities": ["int"],
                     "spellcasting": {"ability": "int", "slots": "full", "canCastRituals": true}},
         "grants": [
           {"type": "proficiency", "proficiency": "savingThrow.int", "classUse": "first"},
           {"type": "proficiency", "proficiency": "weapon.martial.light"},
           {"type": "choice", "id": "spells", "name": "Prepared Spells", "count": "2",
            "from": {"type": "entries", "kind": "spell", "tags": ["mage-spell"],
                     "maximumSpellLevel": "classLevel"}},
           {"type": "choice", "id": "book", "name": "Spellbook", "count": "2", "isOptional": true,
            "from": {"type": "entries", "kind": "spell", "tags": ["mage-spell"],
                     "maximumSpellLevel": "classLevel", "isRitualOnly": true}}]},
        {"id": "witch", "name": "Witch", "text": "", 
         "details": {"kind": "class", "hitDie": 8, "primaryAbilities": ["cha"],
                     "spellcasting": {"ability": "cha", "slots": "pact"}}},
        {"id": "runt", "name": "Runt", "text": "", 
         "details": {"kind": "race", "sizes": ["medium", "small"], "speed": 30},
         "grants": [{"type": "entry", "entry": "blast"}]},
        {"id": "blast", "name": "Blast", "text": "", "tags": ["mage-spell"],
         "details": {"kind": "spell", "level": 1, "school": "evocation", "castingTime": "Action",
                     "range": "60 feet", "duration": "Instantaneous", "isRitual": true},
         "grants": [{"type": "action", "id": "blast", "name": "Blast", "activation": "action",
                     "attack": {"kind": "spell", "range": "ranged"},
                     "save": {"ability": "dex", "dc": "spellDC", "isHalfOnSuccess": true},
                     "damage": [{"amount": "2d6", "type": "fire", "perExtra": "1d6"}]}]},
        {"id": "ward", "name": "Ward", "text": "", "tags": ["mage-spell"],
         "details": {"kind": "spell", "level": 2, "school": "abjuration", "castingTime": "Action",
                     "range": "Self", "duration": "8 hours"},
         "grants": [
           {"type": "effect", "id": "ward", "name": "Ward", "grants": [
             {"type": "modifier", "stat": "armorClassBase", "operation": "atLeast",
              "amount": "13 + mod(dex)", "conditions": ["notWearingArmor"]},
             {"type": "action", "id": "push", "name": "Push", "activation": "bonusAction",
              "save": {"ability": "str", "dc": "spellDC", "isHalfOnSuccess": false}}]},
           {"type": "action", "id": "cast", "name": "Ward2", "activation": "action", "effect": "ward"}]},
        {"id": "wand", "name": "Wand", "text": "", 
         "details": {"kind": "gear"},
         "grants": [
           {"type": "resource", "id": "charges", "name": "Charges", "maximum": "7",
            "recovery": [{"on": "dawn"}]},
           {"type": "spell", "id": "blast", "spell": "blast", "castingLevel": "3", "dc": "15",
            "attackBonus": "9", "costs": [{"resource": "charges", "amount": "2"}]}]},
        {"id": "potion", "name": "Potion", "text": "", 
         "details": {"kind": "gear"},
         "grants": [{"type": "action", "id": "drink", "name": "Drink", "activation": "bonusAction",
                     "healing": {"amount": "2d4 + 2"}, "consumesItem": true}]},
        {"id": "flame", "name": "Flame", "text": "", 
         "details": {"kind": "variant", "item": {"rarity": "rare", "requiresAttunement": true},
                     "bases": {"kind": "weapon", "range": "melee"}, "magicBonus": 2},
         "grants": [{"type": "hitDamage", "amount": "2d6", "damageType": "fire"}]},
        {"id": "rage", "name": "Rage", "text": "", 
         "details": {"kind": "classFeature"},
         "grants": [
           {"type": "resource", "id": "rages", "name": "Rages", "maximum": "2",
            "recovery": [{"on": "longRest"}]},
           {"type": "effect", "id": "rage", "name": "Raging", "grants": [
             {"type": "resistance", "damageType": "slashing"},
             {"type": "rollMode", "on": "abilityCheck.str", "mode": "advantage"},
             {"type": "modifier", "stat": "weaponDamage.melee", "operation": "add", "amount": "2"}]},
           {"type": "action", "id": "start", "name": "Rage", "activation": "bonusAction",
            "costs": [{"resource": "rages", "amount": "1"}], "effect": "rage"},
           {"type": "resource", "id": "pool", "name": "Pool", "maximum": "10", "recovery": []},
           {"type": "action", "id": "touch", "name": "Touch", "activation": "action",
            "costs": [{"resource": "pool", "amount": "1", "maximumAmount": "10"}],
            "healing": {"amount": "1", "perExtra": "1"}}]},
        {"id": "extras", "name": "Extras", "text": "", 
         "details": {"kind": "classFeature"},
         "grants": [
           {"type": "choice", "id": "expertise", "name": "Expertise", "count": "1",
            "from": {"type": "expertise", "proficiencies": ["skill.athletics", "skill.arcana"]}},
           {"type": "choice", "id": "ability", "name": "Ability", "count": "1",
            "from": {"type": "spellcastingAbility", "abilities": ["wis", "cha"]}},
           {"type": "spell", "id": "blast", "spell": "blast"},
           {"type": "unarmedStrike", "damage": "1d6", "abilities": ["dex"]},
           {"type": "hitDamage", "amount": "1d6", "range": "melee", "isSituational": true},
           {"type": "rollMode", "on": "savingThrow.all", "mode": "advantage", "isSituational": true},
           {"type": "rollMode", "on": "skill.stealth", "mode": "advantage"},
           {"type": "immunity", "damageType": "fire"},
           {"type": "conditionImmunity", "condition": "charmed"},
           {"type": "modifier", "stat": "attacksPerAction", "operation": "atLeast", "amount": "2"},
           {"type": "modifier", "stat": "criticalRange", "operation": "atLeast", "amount": "2"},
           {"type": "modifier", "stat": "speed.climb", "operation": "atLeast", "amount": "speed"},
           {"type": "modifier", "stat": "savingThrow.all", "operation": "add", "amount": "1"},
           {"type": "modifier", "stat": "untrainedChecks", "operation": "add", "amount": "1"},
           {"type": "modifier", "stat": "speed.walk", "operation": "add", "amount": "10",
            "conditions": ["notWearingHeavyArmor"]}]}
        """
        let json = #"{"schemaVersion": 1, "id": "test", "name": "Test", "entries": [\#(entries)]}"#
        content = Content(
            srd: ContentStore.srd,
            homebrew: [try StrictJSON.read(Pack.self, data: Data(json.utf8))],
        )
        try #require(content.problems.isEmpty, "\(content.problems)")
    }

    private func id(_ string: String) -> EntryID { EntryID(trusted: string) }

    private func fighter(grants entries: String..., level: Int = 1) throws -> PlayerCharacter {
        var fighter = try exampleFighter()
        fighter.classes[0].level = level
        fighter.grants = try entries.map {
            let json = #"{"type": "entry", "entry": "\#($0)"}"#
            return try StrictJSON.decode(LeveledGrant.self, data: Data(json.utf8))
        }
        return fighter
    }

    private func mage(level: Int) throws -> PlayerCharacter {
        var mage = PlayerCharacter(name: "Mage")
        mage.classes = [.init(id: id("mage"), level: level)]
        mage.baseAbilities[.int] = 16
        mage.answers[try ChoiceKey(string: "mage#spells")] = ["blast", "ward"]
        return mage
    }

    private func apply(_ name: String, _ json: String, to character: inout PlayerCharacter) throws {
        let change = try #require(try CharacterChange(name: name, data: Data(json.utf8)))
        try change.apply(to: &character, content: content)
    }

    private func sheet(_ character: PlayerCharacter) -> Sheet {
        Sheet.derive(character: character, content: content)
    }

    // MARK: - Spells

    @Test
    func countsSpellSlots() {
        func slots(_ classes: (Spellcasting.Slots, Int)...) -> [Int] {
            SpellSlots(classes: classes.map { (slots: $0.0, level: $0.1) }).slots
        }
        #expect(slots((.full, 1)) == [2])
        #expect(slots((.full, 20)) == [4, 3, 3, 3, 3, 2, 2, 1, 1])
        #expect(slots((.half, 1)).isEmpty && slots((.half, 5)) == [4, 2]
            && slots((.halfRoundedUp, 1)) == [2])
        #expect(slots((.half, 20)) == [4, 3, 3, 3, 2])
        #expect(slots((.third, 2)).isEmpty && slots((.third, 3)) == [2])
        // The rulebook's example: Ranger 4 / Sorcerer 3 counts as level 5.
        #expect(slots((.half, 4), (.full, 3)) == [4, 3, 2])
        let pact = SpellSlots(classes: [(slots: .pact, level: 11)])
        #expect(pact.slots.isEmpty && pact.pactCount == 3 && pact.pactLevel == 5)
    }

    @Test
    func castsWithSlots() throws {
        var mage = try mage(level: 3)
        var sheet = sheet(mage)
        #expect(sheet.warnings.isEmpty)
        #expect(sheet.spells.map { $0.name } == ["Blast", "Ward"])
        let blast = sheet.spells[0]
        #expect(blast.castings.map { $0.id } == ["slot-1", "slot-2", "ritual"])
        #expect(blast.castings.map { $0.actions[0].damage[0].amount.string } == ["2d6", "3d6", "2d6"])
        #expect(blast.castings[0].actions[0].save?.dc == 13)
        #expect(blast.castings[0].actions[0].toHit?.total == 5)

        #expect(sheet.armorClass.total == 10)
        try apply("cast", #"{"spell": "ward", "casting": "slot-2"}"#, to: &mage)
        sheet = self.sheet(mage)
        #expect(sheet.armorClass.total == 13)
        #expect(sheet.spellSlots.map { $0.used } == [0, 1])
        try apply("cast", #"{"spell": "ward", "casting": "slot-2"}"#, to: &mage)
        #expect(throws: CharacterChange.Rejection.self) {
            try apply("cast", #"{"spell": "ward", "casting": "slot-2"}"#, to: &mage)
        }
        try apply("effect", #"{"effect": "ward#ward", "isActive": false}"#, to: &mage)
        #expect(self.sheet(mage).armorClass.total == 10)
        try apply("spell-slots", #"{"level": 2, "isPact": false, "used": 1}"#, to: &mage)
        #expect(self.sheet(mage).spellSlots[1].used == 1)
        try apply("rest", #"{"kind": "long"}"#, to: &mage)
        #expect(self.sheet(mage).spellSlots.allSatisfy { $0.used == 0 })
    }

    @Test
    func spellEffectsGiveActions() throws {
        var mage = try mage(level: 3)
        // The spell still goes by the class that has it.
        mage.classes.insert(.init(id: id("witch"), level: 1), at: 0)
        #expect(sheet(mage).actions.isEmpty)
        try apply("cast", #"{"spell": "ward", "casting": "slot-2"}"#, to: &mage)
        let sheet = sheet(mage)
        #expect(sheet.actions.map { $0.name } == ["Push"] && sheet.actions[0].save?.dc == 13)
        #expect(sheet.spells[1].castings[0].actions.map { $0.name } == ["Ward2"])
        try apply("use", #"{"action": "ward#push"}"#, to: &mage)
        try apply("effect", #"{"effect": "ward#ward", "isActive": false}"#, to: &mage)
        #expect(self.sheet(mage).actions.isEmpty)
    }

    /// A spellbook has spells that aren't prepared. Without one, they're gone.
    @Test(arguments: [false, true])
    func spellEffectsShowWhilePreparedOrOn(hasSpellbook: Bool) throws {
        var mage = try mage(level: 3)
        let prepared = try ChoiceKey(string: "mage#spells")
        if hasSpellbook { mage.answers[try ChoiceKey(string: "mage#book")] = ["blast", "ward"] }
        func isOn() -> Bool? { sheet(mage).effects.first { $0.name == "Ward" }?.isActive }

        #expect(isOn() == false)
        mage.answers[prepared] = ["blast"]
        #expect(isOn() == nil)

        mage.answers[prepared] = ["blast", "ward"]
        try apply("effect", #"{"effect": "ward#ward", "isActive": true}"#, to: &mage)
        #expect(isOn() == true)
        mage.answers[prepared] = ["blast"]
        #expect(isOn() == true && sheet(mage).armorClass.total == 13)
        #expect(sheet(mage).effects.count { $0.name == "Ward" } == 1)

        try apply("effect", #"{"effect": "ward#ward", "isActive": false}"#, to: &mage)
        #expect(isOn() == nil && sheet(mage).armorClass.total == 10)
        #expect(mage.activeEffects.isEmpty && mage.appliedEffects == nil)
    }

    @Test
    func onlyOffersSpellsOfLevelsTheCharacterCanCast() throws {
        let sheet = sheet(try mage(level: 1))
        #expect(sheet.choices[0].options.map { $0.name } == ["Blast"])
        #expect(sheet.spells.count == 1 && sheet.warnings.count == 1)
    }

    @Test
    func onlySomeClassesCastRituals() throws {
        var witch = PlayerCharacter(name: "Witch")
        witch.race = id("runt")
        witch.classes = [.init(id: id("witch"), level: 1)]
        #expect(sheet(witch).spells[0].castings.map { $0.id } == ["pact"])
    }

    @Test
    func sizeIsAChoiceAndLimitsHeavyWeapons() throws {
        var runt = PlayerCharacter(name: "Runt")
        runt.race = id("runt")
        runt.inventory = [PlayerCharacter.InventoryItem(
            id: UUID(),
            item: id("srd:weapon/greatsword"),
            quantity: 1,
            isEquipped: true,
            isAttuned: false,
        )]
        #expect(sheet(runt).choices.map { $0.name } == ["Size"])
        let medium = sheet(runt).attacks[0].mode.notes
        runt.answers[try ChoiceKey(string: "runt#size")] = ["small"]
        #expect(sheet(runt).choices[0].answer == ["small"])
        #expect(sheet(runt).attacks[0].mode.notes.count == medium.count + 1)
    }

    @Test
    func pactSlotsComeBackOnAShortRest() throws {
        var mage = try mage(level: 1)
        mage.classes.append(.init(id: id("witch"), level: 3))
        #expect(sheet(mage).spells[0].castings.map { $0.id } == ["slot-1", "pact", "ritual"])
        try apply("cast", #"{"spell": "blast", "casting": "pact"}"#, to: &mage)
        #expect(mage.pactSlotsUsed == 1)
        try apply("rest", #"{"kind": "short"}"#, to: &mage)
        #expect(mage.pactSlotsUsed == 0)
        // Only the first class gives saving throws.
        mage.classes.reverse()
        #expect(!sheet(mage).abilities.contains { $0.isSaveProficient })
    }

    @Test
    func itemsCastSpells() throws {
        var fighter = try fighter()
        try apply("add-item", #"{"item": "wand", "quantity": 1}"#, to: &fighter)
        fighter.inventory[3].isEquipped = true
        let casting = try #require(sheet(fighter).spells.first?.castings.first)
        #expect(sheet(fighter).spells[0].castings.count == 1)
        #expect(casting.level == 3 && casting.actions[0].damage[0].amount.string == "4d6")
        #expect(casting.actions[0].save?.dc == 15 && casting.actions[0].toHit?.total == 9)
        for _ in 0..<3 {
            try apply("cast", #"{"spell": "blast", "casting": "wand#blast"}"#, to: &fighter)
        }
        #expect(sheet(fighter).resources.first { $0.name == "Wand: Charges" }?.used == 6)
        #expect(throws: CharacterChange.Rejection.self) {
            try apply("cast", #"{"spell": "blast", "casting": "wand#blast"}"#, to: &fighter)
        }
    }

    // MARK: - Items

    @Test
    func variantsCombineWithTheirBase() throws {
        var fighter = try fighter()
        #expect(throws: CharacterChange.Rejection.self) {
            try apply("add-item", #"{"item": "flame", "quantity": 1}"#, to: &fighter)
        }
        #expect(throws: CharacterChange.Rejection.self) {
            let shield = #"{"item": "flame", "base": "srd:armor/shield", "quantity": 1}"#
            try apply("add-item", shield, to: &fighter)
        }
        let json = #"{"item": "flame", "base": "srd:weapon/longsword", "quantity": 1}"#
        try apply("add-item", json, to: &fighter)
        fighter.inventory[3].isEquipped = true
        var attack = try #require(sheet(fighter).attacks.first { $0.name == "Flame (Longsword)" })
        #expect(attack.toHit.total == 4 && attack.extraDamage.isEmpty)
        fighter.inventory[3].isAttuned = true
        let attacks = sheet(fighter).attacks
        attack = try #require(attacks.first { $0.name == "Flame (Longsword)" })
        #expect(attack.toHit.total == 6 && attack.damage.amount.string == "1d8 + 4")
        #expect(attack.extraDamage.map { $0.damage.amount.string } == ["2d6"])
        // The ordinary longsword doesn't burn.
        #expect(attacks.first { $0.name == "Longsword" }?.extraDamage.isEmpty == true)
    }

    @Test
    func consumablesWorkFromThePack() throws {
        var fighter = try fighter()
        fighter.damageTaken = 9
        try apply("add-item", #"{"item": "potion", "quantity": 2}"#, to: &fighter)
        #expect(sheet(fighter).actions.first { $0.name == "Drink" }?.healing?.amount.string == "2d4 + 2")
        fighter.inventory[3].note = "Smells odd"
        try apply("use", #"{"action": "potion#drink", "healing": 5}"#, to: &fighter)
        #expect(fighter.damageTaken == 4 && fighter.inventory[3].quantity == 1)
        #expect(fighter.inventory[3].note == "Smells odd")
        try apply("use", #"{"action": "potion#drink", "healing": 5}"#, to: &fighter)
        #expect(fighter.inventory.count == 3)
        #expect(!sheet(fighter).actions.contains { $0.name == "Drink" })
    }

    // MARK: - Features

    @Test
    func effectsTurnOnAndOff() throws {
        var fighter = try fighter(grants: "rage")
        let rage = try PartReference(string: "rage#rage")
        #expect(sheet(fighter).effects.first { $0.id == rage }?.isActive == false)
        try apply("use", #"{"action": "rage#start"}"#, to: &fighter)
        var sheet = sheet(fighter)
        #expect(sheet.effects.first { $0.id == rage }?.isActive == true)
        #expect(sheet.resistances == [.poison, .slashing])
        #expect(sheet.attacks[0].damage.amount.string == "1d8 + 4")
        #expect(sheet.abilities[0].checkMode.mode == .advantage)
        #expect(sheet.skills.first { $0.id == .athletics }?.mode.mode == .advantage)
        #expect(sheet.abilities[0].saveMode.mode == nil)
        try apply("rest", #"{"kind": "long"}"#, to: &fighter)
        sheet = self.sheet(fighter)
        #expect(sheet.resistances == [.poison] && sheet.resources.allSatisfy { $0.used == 0 })
    }

    @Test
    func variableCosts() throws {
        var fighter = try fighter(grants: "rage")
        fighter.damageTaken = 10
        try apply("use", #"{"action": "rage#touch", "amount": 6, "healing": 6}"#, to: &fighter)
        #expect(fighter.damageTaken == 4)
        #expect(sheet(fighter).actions.first { $0.name == "Touch" }?.costs[0].maximumAmount == 4)
        #expect(throws: CharacterChange.Rejection.self) {
            try apply("use", #"{"action": "rage#touch", "amount": 5}"#, to: &fighter)
        }
    }

    @Test
    func otherGrants() throws {
        var fighter = try fighter(grants: "extras")
        fighter.baseAbilities[.cha] = 18
        fighter.baseAbilities[.dex] = 18
        fighter.answers[try ChoiceKey(string: "extras#expertise")] = ["skill.athletics"]
        fighter.answers[try ChoiceKey(string: "srd:class/fighter#skills")] = [
            "skill.athletics",
            "skill.perception",
        ]
        fighter.answers[try ChoiceKey(string: "extras#ability")] = ["cha"]
        let sheet = sheet(fighter)
        #expect(sheet.warnings.isEmpty)
        #expect(sheet.skills.first { $0.id == .athletics }?.bonus.total == 6)
        #expect(sheet.skills.first { $0.id == .arcana }?.bonus.total == 0)
        #expect(sheet.spells[0].castings.map { $0.id } == ["extras#blast"])
        #expect(sheet.spells[0].castings[0].actions[0].save?.dc == 14)
        let unarmed = try #require(sheet.attacks.last)
        #expect(unarmed.damage.amount.string == "1d6 + 4" && unarmed.toHit.total == 6)
        #expect(sheet.attacks[0].extraDamage.map { $0.isSituational } == [true])
        #expect(sheet.attacks[0].criticalFrom == 19 && sheet.attacksPerAction == 2)
        #expect(sheet.abilities[4].saveMode.notes.contains("Maybe: Advantage (Extras)"))
        #expect(sheet.abilities[4].save.total == 2)
        // Chain Mail cancels the Advantage.
        #expect(sheet.skills.first { $0.id == .stealth }?.mode.mode == nil)
        #expect(sheet.skills.first { $0.id == .stealth }?.mode.notes.count == 2)
        #expect(sheet.immunities == [.fire] && sheet.conditionImmunities == ["Charmed"])
        #expect(sheet.otherSpeeds.map { $0.feet.total } == [25] && sheet.speed.total == 25)
    }

    @Test
    func unarmedActionsGoByUnarmedStrikes() throws {
        let json = """
        {"schemaVersion": 1, "id": "test", "name": "Test", "entries": [
          {"id": "palm", "name": "Palm", "text": "", "details": {"kind": "classFeature"},
           "scaling": [{"id": "die", "name": "Die", "values": {"1": "1d4", "5": "1d8"}}],
           "grants": [
             {"type": "action", "id": "palm", "name": "Palm", "activation": "action",
              "attack": {"kind": "unarmed", "range": "melee"},
              "damage": [{"amount": "scale(die)", "type": "force"}]},
             {"type": "modifier", "stat": "unarmedAttack", "operation": "add", "amount": "1"},
             {"type": "rollMode", "on": "attack", "ability": "dex", "mode": "advantage"}]}
        ]}
        """
        let content = Content(
            srd: ContentStore.srd,
            homebrew: [try StrictJSON.read(Pack.self, data: Data(json.utf8))],
        )
        try #require(content.problems.isEmpty, "\(content.problems)")
        var character = try exampleFighter()
        character.inventory = []
        character.baseAbilities[.str] = 12
        character.baseAbilities[.dex] = 18
        let palm = Data(#"{"type": "entry", "entry": "palm"}"#.utf8)
        character.grants = [try StrictJSON.decode(LeveledGrant.self, data: palm)]
        func check(_ characterClass: String, mode: RollModeGrant.Mode?) throws {
            character.classes = [.init(id: id("srd:class/\(characterClass)"), level: 5)]
            let sheet = Sheet.derive(character: character, content: content)
            let action = try #require(sheet.actions.first { $0.name == "Palm" })
            let strike = try #require(sheet.attacks.last)
            #expect(action.toHit?.total == strike.toHit.total)
            #expect(action.mode.mode == mode && strike.mode.mode == mode)
            #expect(action.damage[0].amount.string == "1d8")
        }
        try check("fighter", mode: nil)
        // Martial Arts lets them use Dexterity.
        try check("monk", mode: .advantage)
    }

    @Test
    func sharedUsesArePooled() throws {
        func feature(_ id: String, maximum: String, combining: String = "sum") -> String {
            """
            {"id": "\(id)", "name": "\(id)", "text": "", "details": {"kind": "classFeature"}, "grants": [
              {"type": "resource", "id": "dice", "name": "Dice", "maximum": "\(maximum)",
               "recovery": [{"on": "shortRest"}], "pool": {"key": "dice", "combining": "\(combining)"}}
            ]}
            """
        }
        let json = """
        {"schemaVersion": 1, "id": "test", "name": "Test", "entries": [
          \(feature("first", maximum: "4")), \(feature("second", maximum: "1")),
          \(feature("third", maximum: "3", combining: "highest")),
          \(feature("fourth", maximum: "2", combining: "highest")),
          {"id": "size", "name": "Size", "text": "", "details": {"kind": "classFeature"}, "grants": [],
           "scaling": [{"id": "die", "name": "Die", "values": {"1": "1d6", "2": "1d8"}}]},
          {"id": "trip", "name": "Trip", "text": "", "details": {"kind": "classFeature"}, "grants": [
            {"type": "action", "id": "trip", "name": "Trip", "activation": "free",
             "costs": [{"resource": "first#dice", "amount": "1"}], "roll": "scale(size#die)"}
          ]}
        ]}
        """
        let content = Content(
            srd: ContentStore.srd,
            homebrew: [try StrictJSON.read(Pack.self, data: Data(json.utf8))],
        )
        try #require(content.problems.isEmpty, "\(content.problems)")
        var fighter = try exampleFighter()
        func dice(_ features: String...) throws -> Sheet.Resource? {
            fighter.grants = try (features + ["trip"]).map {
                try StrictJSON.decode(LeveledGrant.self, data: Data(#"{"type": "entry", "entry": "\#($0)"}"#.utf8))
            }
            return Sheet.derive(character: fighter, content: content).resources.first { $0.name == "Dice" }
        }
        let trip = CharacterChange.use(.init(action: try PartReference(string: "trip#trip"), healing: nil, amount: nil, slot: nil, regained: nil))
        #expect(try dice()?.id == nil)
        #expect(throws: CharacterChange.Rejection.self) { try trip.apply(to: &fighter, content: content) }
        #expect(try dice("third", "fourth")?.maximum == 3)
        #expect(try dice("first", "second")?.maximum == 5)
        #expect(try dice("first", "second")?.sources.count == 2)
        // It names one source, but any will do.
        #expect(try dice("second")?.maximum == 1)
        try trip.apply(to: &fighter, content: content)
        #expect(try dice("second")?.used == 1)
        #expect(throws: CharacterChange.Rejection.self) { try trip.apply(to: &fighter, content: content) }
        try CharacterChange.rest(.init(kind: .short, hitDice: nil, healing: nil)).apply(to: &fighter, content: content)
        #expect(try dice("second")?.used == 0)
        // Without what has the scaling, it's the lowest value.
        fighter.classes[0].level = 3
        func roll() -> String? {
            Sheet.derive(character: fighter, content: content).actions.first { $0.name == "Trip" }?.roll?.string
        }
        #expect(roll() == "1d6")
        _ = try dice("size")
        #expect(roll() == "1d8")
    }
}
