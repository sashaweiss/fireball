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
        {"id": "\(id)", "name": "\(id)", "text": "", "details": \(details), "grants": [\(grants)]}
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

    /// Others that use the original's resources, effects, and scaling get the
    /// copy's, unless the character has the original too.
    @Test
    func copiesStandInForOriginals() throws {
        func points(_ id: String, _ amount: Int, copiedFrom: String = "") -> String {
            """
            {"id": "\(id)", "name": "\(id)", "text": "", "details": {"kind": "classFeature"},
             "scaling": [{"id": "die", "name": "Die", "values": {"1": "1d\(amount)"}}],
             "grants": [
               {"type": "resource", "id": "points", "name": "Points", "maximum": "\(amount)",
                "recovery": []},
               {"type": "effect", "id": "glow", "name": "Glow", "grants": []}],
             "copiedFrom": [\(copiedFrom)]}
            """
        }
        let content = try content(
            points("first", 4),
            points("second", 6, copiedFrom: #""first""#),
            points("third", 8, copiedFrom: #""second", "first""#),
            entry("user", #"{"kind": "classFeature"}"#, grants: """
            {"type": "action", "id": "use", "name": "Use", "activation": "action",
             "costs": [{"resource": "first#points", "amount": "1"}],
             "roll": "scale(first#die)", "effect": "first#glow"}
            """),
        )
        func use(_ ids: String...) throws -> Sheet.Action {
            var fighter = try exampleFighter()
            fighter.grants = try (["user"] + ids)
                .map { try grant(#"{"type": "entry", "entry": "\#($0)"}"#) }
            let sheet = Sheet.derive(character: fighter, content: content)
            return try #require(sheet.actions.first { $0.name == "Use" })
        }
        #expect(try use("first").costs[0].resource.string == "first#points")
        let copied = try use("third")
        #expect(copied.costs[0].resource.string == "third#points" && copied.isAvailable)
        #expect(copied.roll?.string == "1d8" && copied.effect?.string == "third#glow")
        #expect(try use("second", "first").costs[0].resource.string == "first#points")
        let unpaid = try use()
        #expect(!unpaid.isAvailable && unpaid.costs[0].name == "Points" && unpaid.costs[0].isMissing)
    }

    /// A copy of the Monk with its own Ki, whose other features are the SRD's.
    @Test
    func copiedClassesCanChangeWhatFeaturesSpend() throws {
        func copy(_ id: String, as newID: String, _ replacements: [String: String]) throws -> String {
            let original = try #require(ContentStore.srd.entries.first { $0.id.string == id })
            var json = String(decoding: try StrictJSON.write(original), as: UTF8.self)
            for (old, new) in replacements {
                try #require(json.contains(old))
                json = json.replacingOccurrences(of: old, with: new)
            }
            var entry = try #require(
                JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
            )
            entry["id"] = newID
            entry["copiedFrom"] = [id]
            return String(decoding: try JSONSerialization.data(withJSONObject: entry), as: UTF8.self)
        }
        let monk = try copy("srd:class/monk", as: "monk", ["srd:feature/ki\"": "zonga\""])
        let zonga = try copy("srd:feature/ki", as: "zonga", ["Ki Points": "Zonga Points"])
        var fighter = try exampleFighter()
        fighter.classes[0] = .init(id: EntryID(trusted: "monk"), level: 5)
        func strike(_ content: Content) throws -> Sheet.Action {
            let actions = Sheet.derive(character: fighter, content: content).actions
            return try #require(actions.first { $0.name == "Stunning Strike" })
        }

        let changed = try content(monk, zonga)
        let before = try strike(changed)
        #expect(before.source.id.string == "srd:feature/stunning-strike" && before.isAvailable)
        #expect(before.costs.map { $0.name } == ["Zonga Points"] && !before.costs[0].isMissing)
        try CharacterChange.use(.init(action: before.id, healing: nil, amount: nil, slot: nil, regained: nil))
            .apply(to: &fighter, content: changed)
        let resources = Sheet.derive(character: fighter, content: changed).resources
        #expect(resources.map { $0.name } == ["Zonga Points"] && resources[0].used == 1)

        // Without the points, there's nothing to spend.
        let removed = try content(monk, entry("zonga", #"{"kind": "classFeature"}"#))
        let after = try strike(removed)
        #expect(!after.isAvailable && after.costs.map { $0.name } == ["Ki Points"])
        #expect(after.costs[0].isMissing)
    }

    /// The character is level 5, with 2 levels of Fighter.
    @Test
    func levelsCanBeTheCharacters() throws {
        let feature = """
        {"id": "%", "name": "%", "text": "", "details": {"kind": "%kind"},
         "scaling": [
           {"id": "own", "name": "Own", "values": {"1": "1", "5": "2"}},
           {"id": "total", "name": "Total", "values": {"1": "10", "5": "20"},
            "usesCharacterLevel": true}],
         "grants": [
           {"type": "modifier", "stat": "initiative", "operation": "add",
            "amount": "scale(own) + scale(total)"},
           {"type": "modifier", "stat": "initiative", "operation": "add", "amount": "100",
            "level": 5},
           {"type": "modifier", "stat": "initiative", "operation": "add", "amount": "1000",
            "level": 5, "usesCharacterLevel": true}]}
        """
        func initiative(kind: String) throws -> Int {
            let given = feature.replacingOccurrences(of: "%kind", with: kind)
                .replacingOccurrences(of: "%", with: "given")
            let content = try content(given, entry(
                "class",
                #"{"kind": "class", "hitDie": 8, "primaryAbilities": ["dex"], "startingEquipment": []}"#,
                grants: #"{"type": "entry", "entry": "given"}"#,
            ))
            var fighter = try exampleFighter()
            fighter.classes = [
                .init(id: EntryID(trusted: "srd:class/fighter"), level: 3),
                .init(id: EntryID(trusted: "class"), level: 2),
            ]
            return Sheet.derive(character: fighter, content: content).initiative.total - 1
        }
        #expect(try initiative(kind: "classFeature") == 1021)
        // A feat goes by the character's level, whichever class it's from.
        #expect(try initiative(kind: "feat") == 1122)
    }

    @Test
    func warnsAboutPrerequisites() throws {
        func feat(_ id: String, _ prerequisites: String) -> String {
            entry(id, #"{"kind": "feat", "prerequisites": {\#(prerequisites)}}"#)
        }
        let content = try content(
            feat("strong", #""abilities": ["str"], "minimumScore": 15"#),
            feat("clever", #""abilities": ["int", "cha"]"#),
            feat("armored", #""proficiencies": ["armor.heavy"]"#),
            feat("next", #""entries": ["strong", "srd:race/elf"]"#),
            feat("several", #""abilities": ["int"], "proficiencies": ["skill.arcana"]"#),
        )
        func warnings(_ feats: String...) throws -> [String] {
            var fighter = try exampleFighter()
            fighter.grants = try feats.map { try grant(#"{"type": "entry", "entry": "\#($0)"}"#) }
            return Sheet.derive(character: fighter, content: content).warnings
        }
        #expect(try warnings("strong", "armored", "next").isEmpty)
        #expect(try warnings("clever") == ["clever needs 13 Intelligence or Charisma"])
        #expect(try warnings("next") == ["next needs strong or Elf"])
        #expect(try warnings("several")
            == ["several needs 13 Intelligence and proficiency in Arcana"])
    }

    @Test
    func turnsNotesOnNumbersIntoEffects() throws {
        let content = try content()
        var fighter = try exampleFighter()
        fighter.grants = try [
            #"{"type": "modifier", "stat": "initiative", "operation": "add", "amount": "5", "note": "while hidden"}"#,
            #"{"type": "resistance", "damageType": "psychic", "note": "While hidden"}"#,
            #"{"type": "rollMode", "on": "attack", "mode": "advantage", "note": "while hidden"}"#,
        ].map { try grant($0) }
        var sheet = Sheet.derive(character: fighter, content: content)
        let initiative = sheet.initiative.total
        // Both share one, and the roll only shows its note.
        #expect(sheet.effects.map { $0.name } == ["While hidden"])
        #expect(!sheet.resistances.contains(.psychic))
        #expect(sheet.attacks[0].mode.mode == nil)
        #expect(sheet.attacks[0].mode.notes == ["Advantage while hidden (Your adjustments)"])

        try CharacterChange.setEffect(.init(effect: sheet.effects[0].id, isActive: true))
            .apply(to: &fighter, content: content)
        sheet = Sheet.derive(character: fighter, content: content)
        #expect(sheet.initiative.total == initiative + 5)
        #expect(sheet.resistances.contains(.psychic))
    }

    @Test
    func checksArmorForAnyGrant() throws {
        let content = try content()
        var fighter = try exampleFighter()
        fighter.grants = try [
            #"{"type": "resistance", "damageType": "psychic", "conditions": ["notWearingArmor"]}"#,
            #"{"type": "resistance", "damageType": "force", "conditions": ["wearingArmor"]}"#,
        ].map { try grant($0) }
        func resists() -> [DamageType] {
            Sheet.derive(character: fighter, content: content).resistances
                .filter { $0 == .psychic || $0 == .force }
        }
        #expect(resists() == [.force])
        fighter.inventory = []
        #expect(resists() == [.psychic])
    }

    @Test
    func showsProseByEntry() throws {
        let content = try content(entry("rule", #"{"kind": "classFeature"}"#, grants: """
        {"type": "prose", "text": "Early."}, {"type": "prose", "text": "Late.", "level": 20}
        """))
        var fighter = try exampleFighter()
        fighter.grants = [try grant(#"{"type": "entry", "entry": "rule"}"#)]
        let sheet = Sheet.derive(character: fighter, content: content)
        #expect(sheet.prose[EntryID(trusted: "rule")] == ["Early."])
    }

    @Test
    func spendsAndRegainsSpellSlots() throws {
        let content = try content(entry("magic", #"{"kind": "classFeature"}"#, grants: """
        {"type": "resource", "id": "points", "name": "Points", "maximum": "9", "recovery": []},
        {"type": "action", "id": "smite", "name": "Smite", "activation": "free",
         "spellSlot": {"maximumCounted": 2}, "regains": [{"resource": "points", "amount": "1", "perExtra": "1"}],
         "damage": [{"amount": "2d8", "perExtra": "1d8"}]},
        {"type": "action", "id": "recover", "name": "Recover", "activation": "free",
         "regainsSlots": {"maximumLevel": "2", "totalLevels": "3"}},
        {"type": "spell", "id": "light", "spell": "srd:spell/shield", "spellSlot": {}}
        """))
        var wizard = try exampleFighter()
        wizard.classes = [.init(id: EntryID(trusted: "srd:class/wizard"), level: 5)]
        wizard.grants = [try grant(#"{"type": "entry", "entry": "magic"}"#)]
        let points = try PartReference(string: "magic#points")
        wizard.resourcesUsed[points] = 9
        func use(_ action: String, slot: String? = nil, regained: [String: Int]? = nil) throws {
            try CharacterChange.use(.init(
                action: try PartReference(string: "magic#\(action)"),
                healing: nil,
                amount: nil,
                slot: slot,
                regained: regained,
            )).apply(to: &wizard, content: content)
        }
        let smite = try #require(
            Sheet.derive(character: wizard, content: content).actions.first { $0.name == "Smite" },
        )
        #expect(smite.slots.map { $0.id } == ["slot-1", "slot-2", "slot-3"])
        #expect(smite.slots.map { $0.extra } == [0, 1, 1])
        #expect(throws: CharacterChange.Rejection.self) { try use("smite") }
        try use("smite", slot: "slot-1")
        #expect(wizard.resourcesUsed[points] == 8)
        try use("smite", slot: "slot-3")
        #expect(wizard.resourcesUsed[points] == 6)
        #expect(wizard.spellSlotsUsed == [1: 1, 3: 1])

        wizard.spellSlotsUsed = [1: 2, 2: 1, 3: 1]
        for regained in [["slot-3": 1], ["slot-1": 3], ["slot-1": 2, "slot-2": 1], ["slot-1": -1], [:]] {
            var copy = wizard
            #expect(throws: CharacterChange.Rejection.self) {
                try CharacterChange.use(.init(
                    action: try PartReference(string: "magic#recover"),
                    healing: nil,
                    amount: nil,
                    slot: nil,
                    regained: regained,
                )).apply(to: &copy, content: content)
            }
        }
        try use("recover", regained: ["slot-1": 1, "slot-2": 1])
        #expect(wizard.spellSlotsUsed == [1: 1, 3: 1])

        // A spell can need both.
        let shield = EntryID(trusted: "srd:spell/shield")
        let castings = Sheet.derive(character: wizard, content: content).spells
            .first { $0.id == shield }?.castings ?? []
        #expect(castings.map { $0.id }
            == ["magic#light/slot-1", "magic#light/slot-2", "magic#light/slot-3"])
        try CharacterChange.cast(.init(spell: shield, casting: "magic#light/slot-2", healing: nil))
            .apply(to: &wizard, content: content)
        #expect(wizard.spellSlotsUsed == [1: 1, 2: 1, 3: 1])
    }

    /// Uses can be more than a maximum that has since dropped.
    @Test
    func regainsFromWhatTheSheetShows() throws {
        let content = try content(entry("magic", #"{"kind": "classFeature"}"#, grants: """
        {"type": "resource", "id": "points", "name": "Points", "maximum": "2", "recovery": []},
        {"type": "action", "id": "slot", "name": "Slot", "activation": "free",
         "regainsSlots": {"maximumLevel": "1"}},
        {"type": "action", "id": "point", "name": "Point", "activation": "free",
         "regains": [{"resource": "points", "amount": "1"}]},
        {"type": "action", "id": "nothing", "name": "Nothing", "activation": "free",
         "regains": [{"resource": "points", "amount": "-1"}]}
        """))
        var wizard = try exampleFighter()
        wizard.classes = [.init(id: EntryID(trusted: "srd:class/wizard"), level: 1)]
        wizard.grants = [try grant(#"{"type": "entry", "entry": "magic"}"#)]
        let points = try PartReference(string: "magic#points")
        wizard.resourcesUsed[points] = 9
        wizard.spellSlotsUsed = [1: 4]
        for action in ["slot", "point", "nothing"] {
            try CharacterChange.use(.init(
                action: try PartReference(string: "magic#\(action)"),
                healing: nil,
                amount: nil,
                slot: nil,
                regained: action == "slot" ? ["slot-1": 1] : nil,
            )).apply(to: &wizard, content: content)
        }
        #expect(wizard.spellSlotsUsed == [1: 1])
        #expect(wizard.resourcesUsed[points] == 1)
    }

    @Test
    func differentNotesAreDifferentEffects() throws {
        let content = try content()
        var fighter = try exampleFighter()
        fighter.grants = try ["+1", "-1", "в ярости", "под водой"].map {
            try grant(#"{"type": "resistance", "damageType": "force", "note": "\#($0)"}"#)
        }
        let effects = Sheet.derive(character: fighter, content: content).effects
        #expect(Set(effects.map { $0.id }).count == 4)
        #expect(try effects.allSatisfy { try PartReference(string: $0.id.string) == $0.id })
    }

    @Test
    func proficienciesCanDependOnSlowArmor() throws {
        let content = try content()
        var fighter = try exampleFighter()
        fighter.grants = [try grant("""
        {"type": "proficiency", "proficiency": "skill.arcana", "conditions": ["slowedByArmor"]}
        """)]
        func isProficient() -> Bool? {
            Sheet.derive(character: fighter, content: content).skills
                .first { $0.name == "Arcana" }?.isProficient
        }
        #expect(isProficient() == false)
        fighter.baseAbilities[.str] = 8
        #expect(isProficient() == true)
    }

    @Test
    func showsWhenSpellBonusesApply() throws {
        let content = try content()
        var fighter = try exampleFighter()
        fighter.grants = try [
            #"{"type": "entry", "entry": "srd:spell/fire-bolt"}"#,
            #"{"type": "spellBonus", "range": "1 mile", "text": "It glows", "note": "while raging"}"#,
        ].map { try grant($0) }
        let spell = Sheet.derive(character: fighter, content: content).spells.first
        #expect(spell?.details.range == "120 feet")
        #expect(spell?.notes.map { $0.text }
            == ["It glows (while raging)", "Range 1 mile (while raging)"])
    }

    /// Classes and the like only have a place on the sheet if they have some.
    @Test
    func showsProseThatIsNotOnAFeature() throws {
        let content = try content(entry(
            "clan",
            #"{"kind": "race", "sizes": ["medium"], "speed": 30}"#,
            grants: #"{"type": "prose", "text": "You float."}"#,
        ))
        var fighter = try exampleFighter()
        fighter.race = EntryID(trusted: "clan")
        fighter.grants = [try grant(#"{"type": "prose", "text": "You owe a favor."}"#)]
        let sheet = Sheet.derive(character: fighter, content: content)
        let names = sheet.features.filter { sheet.prose[$0.id] != nil }.map { $0.name }
        #expect(names == ["clan", "Your adjustments"])
        #expect(!sheet.features.contains { $0.name == "Fighter" })
    }

    @Test
    func copiesOfWeaponsFitTheirVariants() throws {
        let weapon = """
        "category": "martial", "range": "melee", "damage": {"amount": "1d8", "type": "slashing"},
        "properties": []
        """
        let content = try content(
            """
            {"id": "saber", "name": "Saber", "text": "", "copiedFrom": ["srd:weapon/longsword"],
             "details": {"kind": "weapon", \(weapon), "item": {}}}
            """,
            """
            {"id": "relic", "name": "Relic", "text": "", "copiedFrom": ["srd:weapon/longsword"],
             "details": {"kind": "weapon", \(weapon), "item": {"rarity": "rare"}}}
            """,
        )
        let tongue = try #require(content.entries.values.first { $0.name == "Flame Tongue" })
        guard case .variant(let variant) = tongue.details else { return }
        #expect(variant.bases.matches(try #require(content.entries[EntryID(trusted: "saber")])))
        #expect(!variant.bases.matches(try #require(content.entries[EntryID(trusted: "relic")])))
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
            {"id": "bolt", "name": "Bolt", "text": "", 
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
            entry("picks", #"{"kind": "classFeature"}"#, grants: ["a", "b"].map {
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
            entry("shared", #"{"kind": "classFeature"}"#, grants: """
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
