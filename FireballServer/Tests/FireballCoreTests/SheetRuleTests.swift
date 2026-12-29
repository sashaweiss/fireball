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
    func warnsAboutFeaturesPrerequisites() throws {
        let content = try content(
            entry("base", #"{"kind": "classFeature"}"#),
            entry("trick", #"{"kind": "classFeature", "prerequisites": {"entries": ["base", "srd:race/elf"]}}"#),
        )
        func warnings(_ features: String...) throws -> [String] {
            var fighter = try exampleFighter()
            fighter.grants = try features.map {
                try grant(#"{"type": "entry", "entry": "\#($0)"}"#)
            }
            return Sheet.derive(character: fighter, content: content).warnings
        }
        #expect(try warnings("trick") == ["trick needs base or Elf"])
        #expect(try warnings("base", "trick").isEmpty)
    }

    // MARK: - Replacements

    private func feature(
        _ id: String,
        replaces: String = "",
        copiedFrom: String = "",
        grants: String = "",
    ) -> String {
        """
        {"id": "\(id)", "name": "\(id)", "text": "", "details": {"kind": "classFeature"},
         "tags": ["optional-ranger"], "replaces": [\(replaces)], "copiedFrom": [\(copiedFrom)],
         "grants": [\(grants)]}
        """
    }

    /// Only what's added to the character, by ID.
    private func features(_ ids: [String], content: Content) throws -> Set<String> {
        var fighter = try exampleFighter()
        fighter.grants = try ids.map { try grant(#"{"type": "entry", "entry": "\#($0)"}"#) }
        let found = Sheet.derive(character: fighter, content: content).features
        return Set(found.map { $0.id.string }.filter { !$0.contains(":") })
    }

    @Test
    func replacedFeatureComesOffAndBack() throws {
        let content = try content(
            feature("old", grants: """
            {"type": "resource", "id": "uses", "name": "Old uses", "maximum": "2", "recovery": []},
            {"type": "action", "id": "act", "name": "Old act", "activation": "action"},
            {"type": "effect", "id": "glow", "name": "Old glow", "grants": [
              {"type": "modifier", "stat": "initiative", "operation": "add", "amount": "50"}]},
            {"type": "resistance", "damageType": "cold", "isSituational": true},
            {"type": "modifier", "stat": "armorClass", "operation": "add", "amount": "30"},
            {"type": "entry", "entry": "inner"},
            {"type": "choice", "id": "skill", "name": "Old skill", "count": "1",
             "from": {"type": "proficiencies", "proficiencies": ["skill.arcana", "skill.nature"]}}
            """),
            feature("inner"),
            feature("new", replaces: #""old""#),
        )
        var fighter = try exampleFighter()
        fighter.grants = [try grant(#"{"type": "entry", "entry": "old"}"#)]
        fighter.answers[try ChoiceKey(string: "old#skill")] = ["skill.arcana"]
        fighter.activeEffects = [
            PartReference(entry: EntryID(trusted: "old"), part: PartID(trusted: "glow")),
            PartReference(entry: EntryID(trusted: "old"), part: .situational),
        ]
        func json(_ character: PlayerCharacter) throws -> String {
            let sheet = Sheet.derive(character: character, content: content)
            return String(decoding: try StrictJSON.write(sheet), as: UTF8.self)
        }
        func hasArcana(_ character: PlayerCharacter) -> Bool {
            Sheet.derive(character: character, content: content).choices
                .contains { $0.answer == ["skill.arcana"] }
        }
        let before = Sheet.derive(character: fighter, content: content)
        #expect(hasArcana(fighter))
        #expect(before.resistances.contains(.cold))

        var replaced = fighter
        replaced.grants.append(try grant(#"{"type": "entry", "entry": "new"}"#))
        let after = Sheet.derive(character: replaced, content: content)
        #expect(after.features.contains { $0.id.string == "new" })
        #expect(!after.features.contains { ["old", "inner"].contains($0.id.string) })
        let text = try json(replaced)
        for name in ["Old uses", "Old act", "Old glow", "Old skill"] {
            #expect(!text.contains(name), "\(name)")
        }
        #expect(!after.resistances.contains(.cold))
        #expect(after.armorClass.total == before.armorClass.total - 30)
        #expect(after.initiative.total == before.initiative.total - 50)
        #expect(after.warnings == [])

        replaced.grants.removeLast()
        #expect(try json(replaced) == json(fighter))
    }

    @Test
    func replacesCopiesButNotItself() throws {
        let content = try content(
            feature("old"),
            feature("copy", copiedFrom: #""old""#),
            // Made by copying what it replaces.
            feature("new", replaces: #""old""#, copiedFrom: #""old""#),
        )
        #expect(try features(["old", "copy"], content: content) == ["old", "copy"])
        #expect(try features(["old", "copy", "new"], content: content) == ["new"])
        #expect(try features(["new"], content: content) == ["new"])
    }

    @Test
    func replacementsSettle() throws {
        let content = try content(
            feature("a", replaces: #""b""#),
            feature("b", replaces: #""c""#),
            feature("c"),
            feature("left", replaces: #""right""#),
            feature("right", replaces: #""left""#),
            feature("giver", grants: #"{"type": "entry", "entry": "given"}"#),
            feature("given", replaces: #""giver""#),
        )
        for ids in [["a", "b", "c"], ["c", "b", "a"]] {
            #expect(try features(ids, content: content) == ["a", "c"])
        }
        // The first one wins.
        #expect(try features(["left", "right"], content: content) == ["left"])
        #expect(try features(["right", "left"], content: content) == ["right"])
        // Taking away what gives it would take it away too.
        #expect(try features(["giver"], content: content) == ["giver", "given"])
    }

    /// As an optional feature, by picking it.
    @Test
    func pickedFeatureReplacesClassFeature() throws {
        let content = try content(
            feature("explorer", replaces: #""srd:feature/natural-explorer""#),
        )
        var ranger = try exampleFighter()
        ranger.grants = []
        ranger.answers = [:]
        ranger.classes = [.init(id: EntryID(trusted: "srd:class/ranger"), level: 10)]
        func explorers() -> [String] {
            let sheet = Sheet.derive(character: ranger, content: content)
            let sources = sheet.features.map { $0.id.string } + sheet.choices.map { $0.source.id.string }
            return Set(sources).filter { $0.hasSuffix("explorer") }.sorted()
        }
        #expect(explorers() == ["srd:feature/natural-explorer"])
        let key = try ChoiceKey(string: "srd:class/ranger#optional-features")
        ranger.answers[key] = ["explorer"]
        #expect(explorers() == ["explorer"])
        let summary = ContentSummary(content: content, rejected: [])
        #expect(summary.entries.first { $0.id.string == "explorer" }?.replaces.map { $0.name }
            == ["Natural Explorer"])
    }

    @Test
    func rejectsReplacingOtherThings() throws {
        func problems(_ replaces: String) throws -> [String] {
            let json = #"{"schemaVersion": 2, "id": "t", "name": "T", "entries": [\#(feature("a", replaces: replaces))]}"#
            let pack = try StrictJSON.read(Pack.self, data: Data(json.utf8))
            return ContentValidator.issues(
                pack: pack,
                otherEntries: Dictionary(
                    uniqueKeysWithValues: ContentStore.srd.entries.map { ($0.id, $0) },
                ),
            ).map { $0.message }
        }
        #expect(try problems(#""srd:feature/vanish""#) == [])
        #expect(try problems(#""srd:race/elf""#) == ["must be a feature"])
        #expect(try problems(#""a""#) == ["can't be itself"])
        #expect(try problems(#""srd:feature/nope""#) == ["no entry 'srd:feature/nope'"])
    }

    @Test
    func countsAttunedItems() throws {
        let content = try content(feature("soul", grants: """
        {"type": "modifier", "stat": "savingThrow.all", "operation": "add", "amount": "attunedItems"}
        """))
        var fighter = try exampleFighter()
        fighter.inventory = []
        func saves() -> [Int] {
            Sheet.derive(character: fighter, content: content).abilities.map { $0.save.total }
        }
        let before = saves()
        fighter.grants.append(try grant(#"{"type": "entry", "entry": "soul"}"#))
        #expect(saves() == before)
        fighter.inventory = [
            item("srd:weapon/dagger", isAttuned: true),
            item("srd:weapon/club", isAttuned: true),
            item("srd:weapon/mace"),
        ]
        #expect(saves() == before.map { $0 + 2 })
    }

    @Test
    func turnsSituationalNumbersIntoAnEffect() throws {
        let content = try content()
        var fighter = try exampleFighter()
        fighter.grants = try [
            #"{"type": "modifier", "stat": "initiative", "operation": "add", "amount": "5", "isSituational": true}"#,
            #"{"type": "resistance", "damageType": "psychic", "isSituational": true}"#,
            #"{"type": "rollMode", "on": "attack", "mode": "advantage", "isSituational": true}"#,
        ].map { try grant($0) }
        var sheet = Sheet.derive(character: fighter, content: content)
        let initiative = sheet.initiative.total
        // Both share one, and the roll only names its source.
        #expect(sheet.effects.map { $0.name } == ["Your adjustments"])
        #expect(!sheet.resistances.contains(.psychic))
        #expect(sheet.attacks[0].mode.mode == nil)
        #expect(sheet.attacks[0].mode.notes == ["Maybe: Advantage (Your adjustments)"])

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
    func linksToWhatElseAffectsASpell() throws {
        let content = try content()
        var fighter = try exampleFighter()
        fighter.grants = try [
            #"{"type": "entry", "entry": "srd:spell/fire-bolt"}"#,
            #"{"type": "spellBonus", "range": "1 mile", "isSituational": true}"#,
            #"{"type": "spellBonus", "schools": ["evocation"]}"#,
        ].map { try grant($0) }
        let spell = Sheet.derive(character: fighter, content: content).spells.first
        #expect(spell?.details.range == "120 feet")
        #expect(spell?.alsoAffectedBy.map { $0.isSituational } == [true, false])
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

    /// Even with no spells, with every bonus, and only for classes that have
    /// started casting.
    @Test
    func spellcastingShows() throws {
        func details(_ kind: String, _ ability: String, _ slots: String) -> String {
            #"{"kind": "\#(kind)", "hitDie": 6, "primaryAbilities": [], "spellcasting": {"ability": "\#(ability)", "slots": "\#(slots)"}}"#
        }
        let content = try content(
            entry("a", details("class", "cha", "pact"), grants: """
            {"type": "modifier", "stat": "spellAttack", "operation": "add", "amount": "2"},
            {"type": "modifier", "stat": "spellSaveDC", "operation": "add", "amount": "1"},
            {"type": "rollMode", "on": "attack", "mode": "advantage"}
            """),
            entry("b", details("class", "wis", "half")),
            entry("c", #"{"kind": "class", "hitDie": 6, "primaryAbilities": []}"#, grants: """
            {"type": "choice", "id": "subclass", "name": "Subclass", "count": "1",
             "from": {"type": "entries", "kind": "subclass", "tags": []}}
            """),
            entry("d", #"{"kind": "subclass", "class": "c", "spellcasting": {"ability": "int", "slots": "third"}}"#),
        )
        func sheet(_ levels: [String: Int]) -> Sheet {
            var character = PlayerCharacter(name: "Test")
            character.classes = levels.sorted { $0.key < $1.key }
                .map { .init(id: EntryID(trusted: $0.key), level: $0.value) }
            character.baseAbilities[.cha] = 16
            character.answers[ChoiceKey(
                parent: nil,
                entry: EntryID(trusted: "c"),
                choice: PartID(trusted: "subclass"),
            )] = ["d"]
            return Sheet.derive(character: character, content: content)
        }
        let pact = try #require(sheet(["a": 1]).spellcasting.first)
        #expect(pact.ability == .cha)
        #expect(pact.attack.parts.map { $0.amount } == [3, 2, 2])
        #expect(pact.attackMode.mode == .advantage)
        #expect(pact.saveDC.parts.map { $0.amount } == [8, 3, 2, 1])
        #expect(sheet(["b": 1]).spellcasting.isEmpty)
        #expect(sheet(["c": 2]).spellcasting.isEmpty)
        let all = sheet(["a": 1, "b": 2, "c": 3]).spellcasting
        #expect(all.map { $0.characterClass.id.string } == ["a", "b", "c"])
        #expect(all.map { $0.ability } == [.cha, .wis, .int])
    }

    /// A choice can start later than its entry, or not be the character's.
    @Test
    func choicesGrowOnceTheyStart() throws {
        let count = #""count": "scale(known)", "from": {"type": "proficiencies", "proficiencies": ["skill.arcana"]}"#
        let content = try content(#"""
        {"id": "a", "name": "A", "text": "",
         "details": {"kind": "class", "hitDie": 6, "primaryAbilities": []},
         "scaling": [{"id": "known", "name": "Known", "values": {"1": "1", "2": "2", "5": "3"}}],
         "grants": [
          {"type": "choice", "id": "late", "name": "Late", "level": 3, \#(count)},
          {"type": "choice", "id": "pick", "name": "Pick", "count": "1", "from": {"type": "options",
           "options": [{"id": "x", "name": "X", "grants": [
            {"type": "choice", "id": "inner", "name": "Inner", \#(count)}]}]}}
         ]}
        """#)
        func lines(_ answers: [ChoiceKey: [String]]) -> [String] {
            var character = PlayerCharacter(name: "Test")
            character.classes = [.init(id: EntryID(trusted: "a"), level: 6)]
            character.answers = answers
            return Sheet.derive(character: character, content: content).growth
                .map { "\($0.level) \($0.name): \($0.from.string) → \($0.to.string)" }
        }
        #expect(lines([:]) == ["5 Late: 2 → 3"])
        let key = ChoiceKey(parent: nil, entry: EntryID(trusted: "a"), choice: PartID(trusted: "pick"))
        #expect(lines([key: ["x"]]) == ["2 Inner: 1 → 2", "5 Late: 2 → 3", "5 Inner: 2 → 3"])
    }

    @Test
    func improvisedWeaponsAreTheirOwn() throws {
        let content = try content(
            entry("a", #"{"kind": "class", "hitDie": 6, "primaryAbilities": []}"#, grants: """
            {"type": "proficiency", "proficiency": "weapon.simple"},
            {"type": "proficiency", "proficiency": "weapon.martial"}
            """),
            entry("b", #"{"kind": "class", "hitDie": 6, "primaryAbilities": []}"#, grants: """
            {"type": "proficiency", "proficiency": "weapon.Improvised weapons"}
            """),
        )
        func weapons(_ id: String) -> [String] {
            var character = PlayerCharacter(name: "Test")
            character.classes = [.init(id: EntryID(trusted: id), level: 1)]
            return Sheet.derive(character: character, content: content).proficiencies.weapons
        }
        #expect(weapons("a") == ["Martial weapons", "Simple weapons"])
        #expect(weapons("b") == ["Improvised weapons"])
        #expect(VocabularySummary(content: content).proficiencies.contains {
            $0.value == "weapon.Improvised weapons" && $0.name == "Improvised weapons"
        })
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
        let sheet = Sheet.derive(character: character, content: content)
        #expect(sheet.spells.map { $0.castings.first?.actions.first?.save?.dc } == [11, 10])
        #expect(sheet.spellcasting.map { $0.saveDC.total } == [11, 10])
    }

    /// An item can be for some classes' spells, and those of copies of them.
    @Test
    func modifiersCanBeForSomeClassesSpells() throws {
        let caster = #"{"kind": "class", "hitDie": 6, "primaryAbilities": [], "spellcasting": {"ability": "cha", "slots": "full"}}"#
        let spells = #"{"type": "entry", "entry": "srd:spell/acid-splash"}, {"type": "entry", "entry": "srd:spell/fire-bolt"}"#
        let content = try content(
            entry("a", caster, grants: spells),
            entry("b", caster, grants: #"{"type": "entry", "entry": "srd:spell/ray-of-frost"}"#),
            #"{"id": "c", "name": "C", "text": "", "copiedFrom": ["a"], "details": \#(caster), "grants": [\#(spells)]}"#,
            entry("race", #"{"kind": "race", "sizes": ["medium"], "speed": 30}"#, grants: #"{"type": "entry", "entry": "srd:spell/sacred-flame"}"#),
            entry("rod", #"{"kind": "gear"}"#, grants: """
            {"type": "modifier", "stat": "spellAttack", "operation": "add", "amount": "2", "spellClasses": ["a"]},
            {"type": "modifier", "stat": "spellSaveDC", "operation": "add", "amount": "2", "spellClasses": ["a"]}
            """),
        )
        func sheet(_ classes: [String]) -> Sheet {
            var character = PlayerCharacter(name: "Test")
            character.classes = classes.map { .init(id: EntryID(trusted: $0), level: 1) }
            character.race = EntryID(trusted: "race")
            character.inventory = [item("rod")]
            return Sheet.derive(character: character, content: content)
        }
        func numbers(_ sheet: Sheet) -> [String: Int] {
            Dictionary(uniqueKeysWithValues: sheet.spells.compactMap { spell in
                let action = spell.castings.first?.actions.first
                return (action?.toHit?.total ?? action?.save?.dc).map { (spell.name, $0) }
            })
        }
        let both = sheet(["b", "a"])
        #expect(both.spellcasting.map { $0.attack.total } == [2, 4])
        #expect(both.spellcasting.map { $0.saveDC.total } == [10, 12])
        #expect(numbers(both) == [
            "Acid Splash": 12,
            "Fire Bolt": 4,
            "Ray of Frost": 2,
            "Sacred Flame": 10,
        ])
        #expect(sheet(["c"]).spellcasting.map { $0.attack.total } == [4])
        #expect(sheet(["b"]).spellcasting.map { $0.attack.total } == [2])
    }

    @Test
    func extraDamageOfNothingIsLeftOut() throws {
        let content = try content(
            entry("a", #"{"kind": "feat"}"#, grants: """
            {"type": "hitDamage", "amount": "scale(b#die)", "damageType": "fire", "range": "melee", "includesUnarmed": true}
            """),
            """
            {"id": "b", "name": "B", "text": "", "details": {"kind": "classFeature"},
             "scaling": [{"id": "die", "name": "Die", "values": {"3": "1d4"}}]}
            """,
        )
        func damage(_ entries: String...) throws -> [String]? {
            var character = PlayerCharacter(name: "Test")
            character.classes = [.init(id: EntryID(trusted: "srd:class/fighter"), level: 3)]
            character.grants = try entries.map { try grant(#"{"type": "entry", "entry": "\#($0)"}"#) }
            let sheet = Sheet.derive(character: character, content: content)
            let unarmed = sheet.attacks.first { $0.name == "Unarmed Strike" }
            return unarmed?.extraDamage.map { $0.damage.amount.string }
        }
        #expect(try damage("a") == [])
        #expect(try damage("a", "b") == ["1d4"])
    }

    /// Pact Magic casts every spell at its slots' level.
    @Test
    func choicesOfSpellsCanSetTheirLevel() throws {
        func choice(_ level: String) -> String {
            """
            {"type": "choice", "id": "known", "name": "Known", "count": "2", "from": {"type": "entries",
             "kind": "spell", "tags": [], "castingCosts": []\(level)}}
            """
        }
        func levels(_ level: String) throws -> [Int] {
            let content = try content(entry("a", #"{"kind": "feat"}"#, grants: choice(level)))
            var character = PlayerCharacter(name: "Test")
            character.grants = [try grant(#"{"type": "entry", "entry": "a"}"#)]
            character.answers[ChoiceKey(
                parent: nil,
                entry: EntryID(trusted: "a"),
                choice: PartID(trusted: "known"),
            )] = ["srd:spell/burning-hands", "srd:spell/fireball"]
            let sheet = Sheet.derive(character: character, content: content)
            return sheet.spells.compactMap { $0.castings.first?.level }
        }
        #expect(try levels("") == [1, 3])
        #expect(try levels(#", "castingLevel": "2""#) == [2, 3])
        #expect(try levels(#", "castingLevel": "5""#) == [5, 5])
    }

    @Test
    func spellClassesAreOnlyForSpells() {
        let srd = Dictionary(uniqueKeysWithValues: ContentStore.srd.entries.map { ($0.id, $0) })
        func issues(_ stat: String, _ id: String) -> [String] {
            let json = #"""
            {"schemaVersion": 3, "id": "test", "name": "Test", "entries": [
             {"id": "rod", "name": "Rod", "text": "", "details": {"kind": "gear"}, "grants": [
              {"type": "modifier", "stat": "\#(stat)", "operation": "add", "amount": "1",
               "spellClasses": ["\#(id)"]}]}]}
            """#
            do {
                _ = try Pack.read(data: Data(json.utf8), otherEntries: srd)
                return []
            } catch {
                return (error as? ContentError)?.issues.map { $0.message } ?? ["\(error)"]
            }
        }
        #expect(issues("spellAttack", "srd:class/warlock") == [])
        #expect(issues("armorClass", "srd:class/warlock") == ["only for spell attack rolls and save DCs"])
        #expect(issues("spellSaveDC", "srd:spell/shield") == ["'srd:spell/shield' is not a class"])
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

    // MARK: - Effects that outlast their source

    private func set(
        _ effect: String,
        isActive: Bool,
        character: inout PlayerCharacter,
        content: Content,
    ) throws {
        let change = CharacterChange.SetEffect(
            effect: try PartReference(string: effect),
            isActive: isActive,
        )
        try CharacterChange.setEffect(change).apply(to: &character, content: content)
    }

    private func character(_ classes: (id: String, level: Int)...) -> PlayerCharacter {
        var character = PlayerCharacter(name: "Test")
        character.classes = classes.map { .init(id: EntryID(trusted: $0.id), level: $0.level) }
        return character
    }

    @Test
    func effectsFromOthersStayOnWithTheCharactersOwn() throws {
        let content = try content()
        let reckless = "srd:feature/reckless-attack#reckless"
        var fighter = character(("srd:class/fighter", 5))
        try set(reckless, isActive: true, character: &fighter, content: content)
        let sheet = Sheet.derive(character: fighter, content: content)
        #expect(sheet.effects.map { $0.isApplied } == [true])

        fighter.classes = character(("srd:class/barbarian", 5)).classes
        func own() -> [Sheet.Effect] {
            Sheet.derive(character: fighter, content: content).effects
                .filter { $0.id.string == reckless }
        }
        #expect(own().map { $0.isActive } == [true] && own().map { $0.isApplied } == [false])
        // One click ends both.
        try set(reckless, isActive: true, character: &fighter, content: content)
        try set(reckless, isActive: false, character: &fighter, content: content)
        #expect(own().map { $0.isActive } == [false])
        #expect(fighter.activeEffects.isEmpty && fighter.appliedEffects == nil)
    }

    /// Whether the class has the effect, gives the feature, or lets the player
    /// pick it, even in another feature.
    @Test(arguments: ["tinker", "gadget", "pick"])
    func effectsOutlastTheirClass(source: String) throws {
        let effect = """
        {"type": "effect", "id": "fx", "name": "Effect", "level": 3, "grants": [
          {"type": "modifier", "stat": "armorClass", "operation": "add", "amount": "classLevel"}]}
        """
        let content = try content(
            entry("tinker", #"{"kind": "class", "hitDie": 8, "primaryAbilities": []}"#, grants: """
            {"type": "entry", "entry": "gadget"}, {"type": "entry", "entry": "tricks"}, \(effect)
            """),
            entry("gadget", #"{"kind": "classFeature"}"#, grants: effect),
            entry("tricks", #"{"kind": "classFeature"}"#, grants: """
            {"type": "choice", "id": "trick", "name": "Trick", "count": "1",
             "from": {"type": "entries", "kind": "classFeature", "tags": ["trick"]}}
            """),
            """
            {"id": "pick", "name": "Pick", "text": "", "tags": ["trick"],
             "details": {"kind": "classFeature"}, "grants": [\(effect)]}
            """,
        )
        var tinker = character(("tinker", 5), ("srd:class/fighter", 10))
        tinker.activeEffects = [try PartReference(string: "\(source)#fx")]
        if source == "pick" { tinker.answers[try ChoiceKey(string: "tricks#trick")] = ["pick"] }
        func sheet() -> Sheet { Sheet.derive(character: tinker, content: content) }
        #expect(sheet().armorClass.total == 15)
        // Below the level that gives it, then without the class.
        tinker.classes[0].level = 2
        #expect(sheet().effects.filter { $0.isActive }.count == 1)
        #expect(sheet().armorClass.total == 13)
        tinker.classes.removeFirst()
        #expect(sheet().effects.map { $0.isActive } == [true])
        #expect(sheet().armorClass.total > 10)
        try set("\(source)#fx", isActive: false, character: &tinker, content: content)
        #expect(sheet().effects.isEmpty && sheet().armorClass.total == 10)
    }

    /// Without attunement, it's no longer the character's to use.
    @Test
    func leftoverInfusedItemsUseTheInfusersClass() throws {
        func caster(_ ability: String, grants: String = "") -> String {
            entry(ability, """
            {"kind": "class", "hitDie": 8, "primaryAbilities": [],
             "spellcasting": {"ability": "\(ability)", "slots": "full"}}
            """, grants: grants)
        }
        let content = try content(
            caster("wis"),
            caster("cha", grants: #"{"type": "entry", "entry": "forge"}"#),
            entry("forge", #"{"kind": "classFeature"}"#),
            entry("ring", #"{"kind": "gear", "requiresAttunement": true}"#, grants: """
            {"type": "effect", "id": "glow", "name": "Glow", "grants": [
              {"type": "action", "id": "burn", "name": "Burn", "activation": "action",
               "save": {"ability": "dex", "dc": "spellDC"},
               "damage": [{"amount": "classLevel", "type": "fire"}]}]}
            """),
        )
        var caster = character(("wis", 3), ("cha", 1))
        caster.baseAbilities[.cha] = 18
        caster.inventory = [item("ring")]
        caster.inventory[0].infusion = .init(
            feature: EntryID(trusted: "forge"),
            isOwnItem: true,
            isCarriedByOther: false,
        )
        caster.activeEffects = [try PartReference(string: "ring#glow")]
        let sheet = Sheet.derive(character: caster, content: content)
        let burn = try #require(sheet.actions.first { $0.name == "Burn" })
        #expect(burn.save?.dc == 14 && burn.damage[0].amount.string == "1")
    }

    /// Whatever order they were turned on in.
    @Test
    func leftoverTogglesApplyOnce() throws {
        let content = try content(
            entry("outer", #"{"kind": "classFeature"}"#, grants: """
            {"type": "effect", "id": "fx", "name": "Effect", "grants": [
              {"type": "entry", "entry": "inner"}]}
            """),
            entry("inner", #"{"kind": "classFeature"}"#, grants: """
            {"type": "modifier", "stat": "armorClass", "operation": "add", "amount": "2",
             "isSituational": true}
            """),
        )
        var fighter = character(("srd:class/fighter", 5))
        for effects in [["inner#situational", "outer#fx"], ["outer#fx", "inner#situational"]] {
            fighter.activeEffects = try effects.map { try PartReference(string: $0) }
            #expect(Sheet.derive(character: fighter, content: content).armorClass.total == 12)
        }
    }

    @Test
    func ragesOutlastTheirClass() throws {
        let content = try content()
        let rage = try PartReference(string: "srd:feature/rage#raging")
        var barbarian = character(("srd:class/barbarian", 5), ("srd:class/fighter", 12))
        let action = CharacterChange.Use(
            action: try #require(Sheet.derive(character: barbarian, content: content)
                .actions.first { $0.name == "Rage" }).id,
            healing: nil,
            amount: nil,
            slot: nil,
            regained: nil,
        )
        try CharacterChange.use(action).apply(to: &barbarian, content: content)
        #expect(barbarian.activeEffects == [rage])
        barbarian.classes.removeFirst()
        func sheet() -> Sheet { Sheet.derive(character: barbarian, content: content) }
        #expect(sheet().effects.map { $0.isActive } == [true])
        #expect(sheet().resistances.contains(.slashing))
        try set(rage.string, isActive: false, character: &barbarian, content: content)
        #expect(sheet().effects.isEmpty && sheet().resistances.isEmpty)
    }

    /// Only grants that could have been on.
    @Test
    func leftoverSituationalGrantsKeepTheirLevels() throws {
        let content = try content(entry("sense", #"{"kind": "classFeature"}"#, grants: """
        {"type": "immunity", "damageType": "cold", "isSituational": true, "level": 3},
        {"type": "resistance", "damageType": "fire", "isSituational": true, "level": 9}
        """))
        let grants = [try grant(#"{"type": "entry", "entry": "sense"}"#)]
        for level in [5, 2] {
            var fighter = character(("srd:class/fighter", 5))
            fighter.grants = grants
            try set("sense#situational", isActive: true, character: &fighter, content: content)
            fighter.grants = []
            fighter.classes[0].level = level
            let sheet = Sheet.derive(character: fighter, content: content)
            #expect(sheet.immunities == [.cold] && sheet.resistances.isEmpty)
        }
    }

    /// Nothing on the sheet could turn them off.
    @Test
    func effectsThatCannotBeShownEnd() throws {
        let content = try content(entry("stance", #"{"kind": "classFeature"}"#, grants: """
        {"type": "choice", "id": "pick", "name": "Pick", "count": "1", "from": {"type": "options",
          "options": [{"id": "a", "name": "A", "grants": [
            {"type": "immunity", "damageType": "cold", "isSituational": true}]}]}}
        """))
        var fighter = character(("srd:class/fighter", 5))
        fighter.grants = [try grant(#"{"type": "entry", "entry": "stance"}"#)]
        let choice = try #require(Sheet.derive(character: fighter, content: content).choices
            .first { $0.name == "Pick" }).id
        try CharacterChange.answer(.init(choice: choice, answer: ["a"]))
            .apply(to: &fighter, content: content)
        try set("stance#situational", isActive: true, character: &fighter, content: content)
        // Turning something else off leaves alone what isn't installed.
        let missing = try PartReference(string: "gone#gone")
        fighter.activeEffects.append(missing)
        #expect(Sheet.derive(character: fighter, content: content).immunities == [.cold])
        try CharacterChange.answer(.init(choice: choice, answer: []))
            .apply(to: &fighter, content: content)
        #expect(fighter.activeEffects == [missing])
        // Its place is with others' effects.
        fighter.activeEffects = [try PartReference(string: "srd:spell/bane#bane-effect")]
        #expect(Sheet.derive(character: fighter, content: content).effects.isEmpty)
    }

    /// Ones inside an effect that ends do too, even if they'd last by themselves.
    @Test
    func longRestsEndEffectsInsideOthers() throws {
        let content = try content(entry("form", #"{"kind": "classFeature"}"#, grants: """
        {"type": "effect", "id": "outer", "name": "Outer", "grants": [
          {"type": "effect", "id": "inner", "name": "Inner", "outlastsRest": true, "grants": []}]}
        """))
        var fighter = character(("srd:class/fighter", 5))
        fighter.grants = [try grant(#"{"type": "entry", "entry": "form"}"#)]
        try set("form#outer", isActive: true, character: &fighter, content: content)
        try set("form#inner", isActive: true, character: &fighter, content: content)
        try CharacterChange.rest(.init(kind: .long, hitDice: nil, healing: nil))
            .apply(to: &fighter, content: content)
        #expect(fighter.activeEffects.isEmpty)
    }

    /// Someone else has the other one.
    @Test
    func removingAnItemEndsItsEffectIfTheOtherIsLent() throws {
        let content = try content(entry("ring", #"{"kind": "gear"}"#, grants: """
        {"type": "effect", "id": "glow", "name": "Glow", "grants": []}
        """))
        var fighter = character(("srd:class/fighter", 5))
        fighter.inventory = [item("ring"), item("ring")]
        fighter.inventory[1].infusion = .init(
            feature: EntryID(trusted: "ring"),
            isOwnItem: true,
            isCarriedByOther: true,
        )
        try set("ring#glow", isActive: true, character: &fighter, content: content)
        let change = CharacterChange.UpdateItem(
            item: fighter.inventory[0].id,
            quantity: 0,
            note: nil,
        )
        try CharacterChange.updateItem(change).apply(to: &fighter, content: content)
        #expect(fighter.activeEffects.isEmpty)
    }

    // MARK: - Modifiers

    /// Heavy armor stops slowing them once other grants raise their Strength.
    @Test
    func conditionsUseTheFinalScores() throws {
        let content = try content()
        var fighter = try exampleFighter()
        fighter.baseAbilities[.str] = 8
        let slow = try grant("""
        {"type": "proficiency", "proficiency": "skill.arcana", "conditions": ["slowedByArmor"]}
        """)
        func isProficient() -> Bool? {
            Sheet.derive(character: fighter, content: content).skills
                .first { $0.name == "Arcana" }?.isProficient
        }
        fighter.grants = [slow]
        #expect(isProficient() == true)
        fighter.grants.append(try grant("""
        {"type": "modifier", "stat": "abilityScore.str", "operation": "atLeast", "amount": "19"}
        """))
        #expect(isProficient() == false)
    }

    /// The same for stats that several modifiers can name.
    @Test
    func settingReplacesOtherChangesToSaves() throws {
        let content = try content()
        var fighter = try exampleFighter()
        fighter.grants = try [("all", "add", 4), ("wis", "set", 1), ("wis", "add", 2)].map {
            try grant("""
            {"type": "modifier", "stat": "savingThrow.\($0.0)", "operation": "\($0.1)",
             "amount": "\($0.2)"}
            """)
        }
        let save = Sheet.derive(character: fighter, content: content).abilities
            .first { $0.id == .wis }?.save
        #expect(save?.total == 1)
    }

    @Test
    func situationalDamageStaysOutOfTheTotal() throws {
        let content = try content()
        var fighter = try exampleFighter()
        func attack() -> Sheet.Attack {
            Sheet.derive(character: fighter, content: content).attacks[0]
        }
        let usual = attack().damage.amount.string
        fighter.grants = [try grant("""
        {"type": "hitDamage", "amount": "7", "attacks": ["melee"], "isSituational": true}
        """)]
        #expect(attack().damage.amount.string == usual)
        let extra = attack().extraDamage.filter { $0.isSituational }
        #expect(extra.map { $0.damage.amount.string } == ["7"])
    }

    @Test
    func grantsForLaterClassesSkipTheFirst() throws {
        let content = try content(entry("tinker", """
        {"kind": "class", "hitDie": 8, "primaryAbilities": []}
        """, grants: """
        {"type": "proficiency", "proficiency": "tool.Drum", "classUse": "additional"}
        """))
        func tools(_ character: PlayerCharacter) -> [String] {
            Sheet.derive(character: character, content: content).proficiencies.tools
        }
        #expect(tools(character(("tinker", 1), ("srd:class/fighter", 1))).isEmpty)
        #expect(tools(character(("srd:class/fighter", 1), ("tinker", 1))) == ["Drum"])
    }
}
