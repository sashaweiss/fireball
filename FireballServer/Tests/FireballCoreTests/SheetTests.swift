import Foundation
import Testing
@testable import FireballCore

private func id(_ string: String) -> EntryID { EntryID(trusted: string) }

private func parts(_ value: Sheet.Value) -> [String] {
    value.parts.map { "\($0.label) \($0.amount)" }
}

struct SheetTests {
    private let content = Content(srd: ContentStore.srd)

    private func sheet(_ change: (inout PlayerCharacter) -> Void = { _ in }) throws -> Sheet {
        var fighter = try exampleFighter()
        change(&fighter)
        return Sheet.derive(character: fighter, content: content)
    }

    private func unequip(_ item: String) -> (inout PlayerCharacter) -> Void {
        { character in
            for index in character.inventory.indices
                where character.inventory[index].item?.string == item
            {
                character.inventory[index].isEquipped = false
            }
        }
    }

    // MARK: - Choices

    @Test
    func optionsSayWhatTheyDo() {
        var entry = Entry(id: id("srd:feature/test"), name: "Test", grants: [])
        entry.text = """
        Choose one.

        - **Bear.** You are tough.
        - **Elk.** You are fast.

        **Wolf.** You hunt.

        In packs.

        ### After
        """
        #expect(entry.text(option: "Bear Aspect") == "**Bear.** You are tough.")
        #expect(entry.text(option: "Elk") == "**Elk.** You are fast.")
        #expect(entry.text(option: "Wolf") == "**Wolf.** You hunt.\n\nIn packs.")
        #expect(entry.text(option: "Bearded") == nil)
    }

    // MARK: - The example Fighter, worked out by hand

    @Test
    func exampleFighterNumbers() throws {
        let sheet = try sheet()
        #expect(sheet.warnings.isEmpty)
        #expect(sheet.race?.name == "Dwarf" && sheet.subrace?.name == "Hill Dwarf")
        #expect(sheet.abilities.map { $0.score.total } == [15, 13, 16, 8, 13, 10])
        #expect(sheet.abilities.map { $0.modifier } == [2, 1, 3, -1, 1, 0])
        #expect(sheet.abilities.map { $0.save.total } == [4, 1, 5, -1, 1, 0])
        #expect(parts(sheet.hitPoints.maximum) == [
            "Fighter 10",
            "Constitution 3",
            "Dwarven Toughness 1",
        ])
        #expect(parts(sheet.armorClass) == ["Chain Mail 16", "Shield 2", "Defense 1"])
        #expect(sheet.proficiencyBonus == 2)
        #expect(sheet.initiative.total == 1)
        #expect(sheet.speed.total == 25)
        #expect(sheet.senses.map { $0.feet.total } == [60])
        #expect(sheet.passivePerception.total == 13)
        #expect(sheet.resistances == [.poison])
        let proficient = sheet.skills.filter { $0.isProficient }.map { $0.name }
        #expect(proficient == ["Insight", "Perception", "Religion", "Survival"])
        #expect(sheet.skills.first { $0.id == .survival }?.bonus.total == 3)
        #expect(sheet.proficiencies.languages == ["Common", "Dwarvish", "Elvish", "Giant"])
        #expect(sheet.proficiencies.tools == ["Brewer’s Supplies"])
        #expect(sheet.carriedWeight == 64)
    }

    @Test
    func attacksDependOnEquipment() throws {
        let armed = try sheet()
        #expect(armed.attacks.map { $0.name } == ["Longsword", "Unarmed Strike"])
        #expect(parts(armed.attacks[0].toHit) == ["Strength 2", "Proficiency 2"])
        #expect(armed.attacks[0].damage.amount.string == "1d8 + 2")
        #expect(armed.attacks[1].damage.amount.string == "3")

        let noShield = try sheet(unequip("srd:armor/shield"))
        #expect(noShield.armorClass.total == 17)
        #expect(noShield.attacks[1].isTwoHanded)
        #expect(noShield.attacks[1].damage.amount.string == "1d10 + 2")

        let noArmor = try sheet {
            unequip("srd:armor/shield")(&$0)
            unequip("srd:armor/chain-mail")(&$0)
        }
        #expect(parts(noArmor.armorClass) == ["Unarmored 10", "Dexterity 1"])
        #expect(try sheet(unequip("srd:weapon/longsword")).attacks.count == 1)
    }

    @Test
    func secondWind() throws {
        let resource = PartReference(
            entry: id("srd:feature/second-wind"),
            part: try PartID(string: "second-wind"),
        )
        var sheet = try sheet()
        let action = try #require(sheet.actions.first { $0.name == "Second Wind" })
        #expect(action.healing?.amount.string == "1d10 + 1")
        #expect(action.isAvailable && action.activation == .bonusAction)
        #expect(sheet.resources.first { $0.id == resource }?.maximum == 1)

        sheet = try self.sheet {
            $0.classes[0].level = 10
            $0.resourcesUsed[resource] = 1
        }
        #expect(sheet.resources.first { $0.id == resource }?.maximum == 1)
        #expect(sheet.actions.first { $0.name == "Second Wind" }?.isAvailable == false)
        // 10 + 9 * 6, plus 3 a level for Constitution and 1 for Toughness.
        #expect(sheet.hitPoints.maximum.total == 104)
        #expect(sheet.proficiencyBonus == 4)
    }

    // MARK: - Rules

    @Test
    func armorRules() throws {
        // Chain mail needs 13 Strength.
        let weak = try sheet { $0.baseAbilities[.str] = 8 }
        #expect(weak.speed.total == 25)
        // Without proficiency, armor and shields still give AC.
        let unproficient = try sheet { $0.classes = [] }
        #expect(unproficient.armorClass.total == 18)
        #expect(unproficient.warnings.count == 2)
    }

    @Test
    func currentHitPointsStayInRange() throws {
        #expect(try sheet { $0.damageTaken = 5 }.hitPoints.current == 9)
        #expect(try sheet { $0.damageTaken = 99 }.hitPoints.current == 0)
    }

    private func maximum(
        _ classes: [PlayerCharacter.ClassLevel],
        constitution: Int = 10,
        _ change: (inout PlayerCharacter) -> Void = { _ in },
    ) throws -> Sheet.HitPoints {
        try sheet {
            $0.race = nil
            $0.answers = [:]
            $0.grants = []
            $0.classes = classes
            $0.baseAbilities[.con] = constitution
            change(&$0)
        }.hitPoints
    }

    private func level(
        _ name: String,
        _ level: Int,
        _ hitPoints: [Int: Int]? = nil,
    ) -> PlayerCharacter.ClassLevel {
        .init(id: EntryID(trusted: "srd:class/\(name)"), level: level, hitPoints: hitPoints)
    }

    @Test
    func levelsGiveWhatWasRolled() throws {
        #expect(try parts(maximum([level("fighter", 4)]).maximum) == ["Fighter 28"])
        // The first level can't be rolled, and later ones don't count yet.
        let rolled = try maximum([level("fighter", 4, [1: 1, 2: 9, 4: 1, 5: 10])], constitution: 14)
        #expect(parts(rolled.maximum) == ["Fighter 26", "Constitution 8"])
        #expect(rolled.levels.map { $0.amount } == [10, 9, 6, 1])
        #expect(rolled.levels.map { $0.usual } == [10, 6, 6, 6])
        #expect(rolled.levels.map { $0.isFixed } == [true, false, false, false])
        // Another class's first level can.
        let both = try maximum([level("fighter", 1), level("wizard", 2, [1: 2])])
        #expect(parts(both.maximum) == ["Fighter 10", "Wizard 6"])
        #expect(both.levels.map { $0.die } == [10, 6, 6])
        // Each level gives at least 1.
        #expect(try maximum([level("fighter", 3, [2: 1, 3: 4])], constitution: 6).maximum.total == 11)
    }

    @Test
    func maximumCanBeChanged() throws {
        let fighter = [level("fighter", 4)]
        let usual = try maximum(fighter)
        #expect(usual.usualMaximum == nil && usual.maximum.total == 28)
        let aided = try maximum(fighter) {
            $0.hitPointModifier = 5
            $0.damageTaken = 10
        }
        #expect(parts(aided.maximum) == ["Fighter 28", "Modifier 5"])
        #expect(aided.usualMaximum == 28 && aided.current == 23)
        let set = try maximum(fighter) {
            $0.hitPointModifier = 5
            $0.hitPointOverride = 60
        }
        #expect(parts(set.maximum) == ["Override 60"])
        #expect(set.usualMaximum == 28)
        #expect(try maximum(fighter) { $0.hitPointModifier = -99 }.maximum.total == 1)
    }

    @Test
    func ownGrantsApply() throws {
        let sheet = try sheet {
            let json = """
            {"type": "modifier", "stat": "armorClass", "operation": "add", "amount": "2"}
            """
            $0.grants = [try! StrictJSON.decode(LeveledGrant.self, data: Data(json.utf8))]
        }
        #expect(parts(sheet.armorClass).last == "Your adjustments 2")
    }

    // MARK: - Choices

    @Test
    func listsChoices() throws {
        let sheet = try sheet { $0.answers = [:] }
        #expect(sheet.choices.map { $0.name } == [
            "+2",
            "Tools",
            "Subrace",
            "Languages",
            "Fighter Skills",
            "Fighting Style",
        ])
        #expect(sheet.choices.map { $0.count } == [1, 1, 1, 2, 2, 1])
        #expect(sheet.choices[5].options.map { $0.name } == [
            "Archery",
            "Defense",
            "Dueling",
            "Great Weapon Fighting",
            "Protection",
            "Two-Weapon Fighting",
        ])
        #expect(sheet.warnings.isEmpty)
        #expect(sheet.armorClass.total == 18)
    }

    @Test
    func ignoresAnswersThatDontFit() throws {
        let sheet = try sheet {
            $0.answers = [
                try! ChoiceKey(string: "srd:background/acolyte#languages"): ["language.Elvish", "x"],
                try! ChoiceKey(string: "srd:feature/fighter-fighting-style#picks"): ["srd:feature/second-wind"],
                try! ChoiceKey(string: "srd:class/fighter#skills"): [
                    "skill.history",
                    "skill.athletics",
                    "skill.perception",
                ],
            ]
        }
        #expect(sheet.warnings.count == 3)
        #expect(!sheet.skills.contains { $0.id == .perception && $0.isProficient })
    }

    @Test
    func noticesRepeatedProficiencies() throws {
        let sheet = try sheet {
            // Acolytes have Insight already.
            $0.answers[try! ChoiceKey(string: "srd:class/fighter#skills")] = [
                "skill.insight",
                "skill.survival",
            ]
        }
        #expect(sheet.notices == ["You have Insight from both Fighter and Acolyte"])
        let skills = try #require(sheet.choices.first { $0.id.string == "srd:class/fighter#skills" })
        #expect(skills.characterClass?.string == "srd:class/fighter")
        #expect(skills.options.filter { $0.alsoFrom != nil }.map { $0.name } == ["Insight"])
        #expect(sheet.warnings.isEmpty)
    }

    @Test
    func reportsMissingContent() throws {
        let sheet = try sheet {
            $0.race = id("gone")
            $0.inventory[2] = .init(
                id: UUID(),
                item: id("lost"),
                base: nil,
                quantity: 1,
                isEquipped: true,
                isAttuned: false,
            )
        }
        #expect(sheet.race?.name == "Missing homebrew")
        #expect(sheet.isMissingContent && sheet.warnings.count == 1)
        #expect(sheet.warnings[0].contains("2 homebrew entries"))
    }

    @Test
    func keepsPicksOfMissingContent() throws {
        let key = try ChoiceKey(string: "srd:feature/wizard-spellcasting#spellbook")
        let saved = [
            "tides:spell/undertow",
            "srd:spell/shield",
            // Doesn't fit, but maybe because of what's missing.
            "srd:spell/cure-wounds",
        ]
        let wizard = try sheet {
            $0.classes = [.init(id: id("srd:class/wizard"), level: 3)]
            $0.race = id("reefs:race/crab-folk")
            $0.answers = [key: saved]
        }
        let choice = try #require(wizard.choices.first { $0.id == key })
        #expect(choice.answer == Array(saved.prefix(2)))
        #expect(choice.unusedPicks == ["srd:spell/cure-wounds"])
        #expect(choice.options.contains {
            $0 == .init(value: saved[0], name: "Undertow (missing)")
        })
        #expect(wizard.race?.name == "Crab Folk")
        #expect(wizard.warnings.count { $0.contains("content that isn't here") } == 1)
        #expect(wizard.warnings[0].contains("Crab Folk (REEFS), Undertow (TIDES)."))
        #expect(!wizard.warnings.contains { $0.contains("isn't an option") })
    }

    // MARK: - Homebrew

    @Test
    func homebrewClassAndWeapon() throws {
        let prefix = "0b9f2c52-5a0e-4f43-8d6b-6f1d0c5b1a0"
        let pack = try Pack.read(
            data: fixture("homebrew"),
            otherEntries: Dictionary(uniqueKeysWithValues: ContentStore.srd.entries.map {
                ($0.id, $0)
            }),
        )
        let content = Content(srd: ContentStore.srd, homebrew: [pack])
        var character = PlayerCharacter(name: "Marin")
        character.classes = [.init(id: id(prefix + "1"), level: 5)]
        character.baseAbilities = [.str: 14, .dex: 14, .con: 12, .int: 10, .wis: 16, .cha: 8]
        character.answers = [
            try ChoiceKey(string: prefix + "2#blessing"): ["currents"],
        ]
        character.inventory = [.init(
            id: UUID(),
            item: id(prefix + "4"),
            quantity: 1,
            isEquipped: true,
            isAttuned: true,
        )]
        var sheet = Sheet.derive(character: character, content: content)
        #expect(sheet.warnings == ["Expertise in Athletics needs proficiency in it"])
        // 8 + 4 * 5, plus 1 a level.
        #expect(sheet.hitPoints.maximum.total == 33)
        #expect(parts(sheet.armorClass) == ["Tidal Reserve 15"])
        #expect(sheet.speed.total == 35)
        let tide = try #require(sheet.resources.first { $0.name == "Tide" })
        #expect(tide.maximum == 13)
        let riptide = try #require(sheet.actions.first { $0.name == "Riptide" })
        #expect(riptide.save?.dc == 14)
        #expect(riptide.damage[0].amount.string == "1d8")
        #expect(riptide.costs[0].resource == tide.id && riptide.isAvailable)
        let glaive = sheet.attacks[0]
        #expect(parts(glaive.toHit) == ["Strength 2", "Proficiency 3", "Coral Glaive 1"])
        #expect(glaive.damage.amount.string == "1d10 + 3" && glaive.range == "10 ft.")
        #expect(sheet.actions.contains { $0.name == "Mend" })

        // Without attunement, the magic is gone.
        character.inventory[0].isAttuned = false
        sheet = Sheet.derive(character: character, content: content)
        #expect(sheet.attacks[0].toHit.total == 5)
        #expect(!sheet.actions.contains { $0.name == "Mend" })
    }

    // MARK: - Amounts

    @Test
    func formatsAmounts() {
        #expect(Amount().string == "0")
        #expect(Amount(bonus: -2).string == "-2")
        #expect(Amount(dice: [.init(count: 2, sides: 6)], bonus: -1).string == "2d6 - 1")
        let sum = Amount(dice: [.init(count: 1, sides: 6)]) + Amount(dice: [
            .init(count: 1, sides: 6),
            .init(count: -1, sides: 4),
        ])
        #expect(sum.string == "2d6 - 1d4")
        #expect(abilityModifier(score: 9) == -1 && abilityModifier(score: 1) == -5)
        #expect([1, 4, 5, 8, 9, 20].map { proficiencyBonus(level: $0) } == [2, 2, 3, 3, 4, 6])
    }

    // MARK: - Features that change rolls and spells

    private func character(_ classID: String, level: Int, answers: [String: [String]]) throws -> Sheet {
        var character = try exampleFighter()
        character.classes = [PlayerCharacter.ClassLevel(id: id(classID), level: level)]
        character.baseAbilities[.cha] = 16
        character.inventory = []
        character.answers = try Dictionary(uniqueKeysWithValues: answers.map {
            (try ChoiceKey(string: $0.key), $0.value)
        })
        return Sheet.derive(character: character, content: content)
    }

    @Test
    func reliableTalentNeedsProficiency() throws {
        let answers = ["srd:class/rogue#skills": ["skill.stealth", "skill.athletics"]]
        let low = try character("srd:class/rogue", level: 10, answers: answers)
        #expect(low.skills.allSatisfy { $0.mode.minimum == nil })
        let sheet = try character("srd:class/rogue", level: 11, answers: answers)
        #expect(sheet.skills.allSatisfy { $0.mode.minimum == ($0.isProficient ? 10 : nil) })
        #expect(sheet.skills.contains { $0.isProficient })
        #expect(sheet.abilities.allSatisfy { $0.checkMode.minimum == nil && $0.saveMode.minimum == nil })
    }

    @Test
    func expertiseOnlyOffersProficiencies() throws {
        let sheet = try character("srd:class/rogue", level: 1, answers: [
            "srd:class/rogue#skills": ["skill.stealth", "skill.athletics"],
            "srd:feature/rogue-expertise#skills": ["skill.stealth", "skill.arcana"],
        ])
        let choice = try #require(sheet.choices.first { $0.name == "Expertise" })
        let proficient = Set(sheet.skills.filter { $0.isProficient }.map { "skill.\($0.id.rawValue)" })
        #expect(Set(choice.options.map { $0.value }) == proficient.union(["tool.Thieves’ Tools"]))
        #expect(choice.answer == ["skill.stealth"] && choice.unusedPicks == ["skill.arcana"])
        #expect(sheet.warnings.contains { $0.contains("Expertise in Arcana needs proficiency") })
    }

    @Test
    func invocationsImproveEldritchBlast() throws {
        let sheet = try character("srd:class/warlock", level: 5, answers: [
            "srd:feature/pact-magic#cantrips": ["srd:spell/eldritch-blast", "srd:spell/chill-touch"],
            "srd:feature/eldritch-invocations#picks": [
                "srd:feature/agonizing-blast",
                "srd:feature/eldritch-spear",
                "srd:feature/repelling-blast",
            ],
        ])
        let blast = try #require(sheet.spells.first { $0.name == "Eldritch Blast" })
        let action = blast.castings[0].actions[0]
        #expect(action.damage[0].amount.string == "1d10 + 3" && action.attackCount == 2)
        #expect(blast.details.range == "300 feet")
        #expect(blast.alsoAffectedBy.map { $0.source.name } == ["Repelling Blast"])
        let touch = try #require(sheet.spells.first { $0.name == "Chill Touch" })
        #expect(!touch.castings[0].actions[0].damage[0].amount.string.contains("+"))
        #expect(touch.alsoAffectedBy.isEmpty)
        let feature = try #require(sheet.features.first { $0.name == "Agonizing Blast" })
        #expect(feature.level == 2 && feature.characterClass == id("srd:class/warlock"))
    }
}
