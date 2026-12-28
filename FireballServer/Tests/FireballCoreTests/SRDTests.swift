import Foundation
import Testing
@testable import FireballCore

/// Checks the bundled SRD as characters use it.
struct SRDTests {
    private let content = Content(srd: ContentStore.srd)

    /// Answers every choice, starting from an option that differs by `seed`.
    private func fill(_ character: PlayerCharacter, seed: Int) -> PlayerCharacter {
        var character = character
        for _ in 0..<10 {
            let open = Sheet.derive(character: character, content: content).choices.filter {
                $0.answer.count < $0.count && !$0.isOptional
            }
            guard !open.isEmpty else { break }
            // The pickiest first, so that others don't use up its options.
            for choice in open.sorted(by: { $0.options.count < $1.options.count }) {
                let options = choice.options.map { $0.value }
                let taken = Set(character.answers.values.joined())
                let free = options.filter { !taken.contains($0) }
                let pool = choice.maximumEach > 1 || free.count < choice.count ? options : free
                character.answers[choice.id] = (0..<min(choice.count, pool.count)).map {
                    pool[(seed * 7 + $0) % pool.count]
                }
            }
        }
        return character
    }

    private func character(
        _ classes: [(String, Int)],
        race: String = "human",
        abilities: [Ability: Int] = [:],
        answers: [String: [String]] = [:],
    ) throws -> PlayerCharacter {
        var character = try exampleFighter()
        character.inventory = []
        character.grants = []
        character.answers = [:]
        for (key, answer) in answers {
            character.answers[try ChoiceKey(string: "srd:\(key)")] = answer
        }
        character.race = EntryID(trusted: "srd:race/\(race)")
        character.classes = classes.map {
            .init(id: EntryID(trusted: "srd:class/\($0.0)"), level: $0.1)
        }
        for ability in Ability.allCases {
            character.baseAbilities[ability] = abilities[ability] ?? 10
        }
        return character
    }

    private func sheet(_ character: PlayerCharacter) -> Sheet {
        Sheet.derive(character: character, content: content)
    }

    @Test(arguments: [
        "barbarian",
        "bard",
        "cleric",
        "druid",
        "fighter",
        "monk",
        "paladin",
        "ranger",
        "rogue",
        "sorcerer",
        "warlock",
        "wizard",
    ])
    func everyLevelWorks(name: String) throws {
        let race = [
            "dragonborn",
            "dwarf",
            "elf",
            "gnome",
            "half-elf",
            "half-orc",
            "halfling",
            "human",
            "tiefling",
        ]
        for level in 1...20 {
            let empty = try character([(name, level)], race: race[level % race.count])
            let sheet = sheet(fill(empty, seed: level))
            // Filling choices blindly wastes some picks.
            let warnings = sheet.warnings.filter {
                !$0.contains("needs proficiency") && !$0.contains("can't go above")
                    && !$0.contains("already have Grappler") && $0 != "Grappler needs 13 Strength"
            }
            #expect(warnings == [], "level \(level)")
            for choice in sheet.choices where !choice.isOptional {
                #expect(
                    choice.answer.count == choice.count,
                    "level \(level): \(choice.name) of \(choice.source.name)",
                )
            }
        }
    }

    @Test
    func barbarian() throws {
        var barbarian = try character([("barbarian", 9)], abilities: [.str: 16, .con: 14, .dex: 12])
        #expect(sheet(barbarian).armorClass.total == 13)
        #expect(sheet(barbarian).speed.total == 40)
        barbarian.activeEffects = [try PartReference(string: "srd:feature/rage#raging")]
        let raging = sheet(barbarian)
        #expect(raging.attacks[0].damage.amount.string == "7")
        #expect(raging.resistances == [.bludgeoning, .piercing, .slashing])
        #expect(raging.resources.first { $0.name == "Rage" }?.maximum == 4)
    }

    @Test
    func monk() throws {
        var monk = try character([("monk", 5)], abilities: [.dex: 16, .wis: 14])
        monk.inventory = [.init(
            id: UUID(),
            item: EntryID(trusted: "srd:weapon/dagger"),
            base: nil,
            quantity: 1,
            isEquipped: true,
            isAttuned: false,
        )]
        let sheet = sheet(monk)
        #expect(sheet.armorClass.total == 15 && sheet.speed.total == 40)
        #expect(sheet.attacks.map { $0.damage.amount.string } == ["1d6 + 3", "1d6 + 3"])
        #expect(sheet.attacksPerAction == 2)
        let deflect = sheet.actions.first { $0.name == "Deflect Missiles" }
        #expect(deflect?.roll?.string == "1d10 + 8")
    }

    private func carried(_ item: String, isAttuned: Bool = false) -> PlayerCharacter.InventoryItem {
        .init(
            id: UUID(),
            item: EntryID(trusted: "srd:\(item)"),
            base: nil,
            quantity: 1,
            isEquipped: true,
            isAttuned: isAttuned,
        )
    }

    @Test
    func martialArtsNeedNoArmor() throws {
        var monk = try character([("monk", 5)], abilities: [.str: 12, .dex: 16])
        monk.inventory = [carried("weapon/quarterstaff"), carried("armor/leather-armor")]
        // The Quarterstaff in one hand, in two, and an Unarmed Strike.
        #expect(sheet(monk).attacks.map { $0.damage.amount.string }
            == ["1d6 + 1", "1d8 + 1", "2"])
        monk.inventory.removeLast()
        #expect(sheet(monk).attacks.map { $0.damage.amount.string }
            == ["1d6 + 3", "1d8 + 3", "1d6 + 3"])
    }

    @Test
    func rageNeedsStrength() throws {
        var barbarian = try character([("barbarian", 5)], abilities: [.str: 12, .dex: 16])
        barbarian.inventory = [carried("weapon/dagger"), carried("weapon/mace")]
        barbarian.activeEffects = [
            try PartReference(string: "srd:feature/rage#raging"),
            try PartReference(string: "srd:feature/reckless-attack#reckless"),
        ]
        let attacks = sheet(barbarian).attacks
        #expect(attacks.map { $0.damage.amount.string } == ["1d4 + 3", "1d6 + 3", "4"])
        #expect(attacks.map { $0.mode.mode } == [nil, .advantage, .advantage])
    }

    @Test
    func speedBonusesAddToAHigherBase() throws {
        let elf = try character(
            [("barbarian", 5)],
            race: "elf",
            answers: ["race/elf#subrace": ["srd:subrace/high-elf"]],
        )
        #expect(sheet(elf).speed.total == 40)
    }

    @Test
    func situationalDamageIsAnAction() throws {
        var rogue = try character([("rogue", 5)])
        rogue.inventory = [carried("weapon/dagger")]
        let sheet = sheet(rogue)
        let sneakAttack = try #require(sheet.actions.first { $0.name == "Sneak Attack" })
        #expect(sneakAttack.activation == .free)
        #expect(sneakAttack.damage.map { $0.amount.string } == ["3d6"])
        #expect(sheet.attacks.allSatisfy { $0.extraDamage.isEmpty })
    }

    @Test
    func actionsGoByWhatTheyTake() throws {
        let sheet = try sheet(character([("rogue", 5), ("paladin", 3)]))
        #expect(sheet.actions.map { $0.name } == [
            "Divine Sense",
            "Lay on Hands",
            "Lay on Hands: Cure",
            "Cunning Action: Dash",
            "Cunning Action: Disengage",
            "Cunning Action: Hide",
            "Uncanny Dodge",
            "Sneak Attack",
            "Divine Smite",
        ])
    }

    @Test
    func improvedDivineSmiteNeedsAWeapon() throws {
        var paladin = try character([("paladin", 11)])
        paladin.inventory = [carried("weapon/mace"), carried("weapon/longbow")]
        #expect(sheet(paladin).attacks.map { $0.extraDamage.map { $0.damage.amount.string } }
            == [["1d8"], [], []])
    }

    @Test
    func items() throws {
        var wizard = try character([("wizard", 5)], abilities: [.int: 16])
        let before = sheet(wizard).armorClass.total
        wizard.inventory = [
            carried("magic-item/staff-of-power", isAttuned: true),
            carried("magic-item/ring-of-the-ram", isAttuned: true),
        ]
        let sheet = sheet(wizard)
        #expect(sheet.armorClass.total == before + 2)
        #expect(sheet.actions.first { $0.name == "Ring of the Ram" }?.toHit?.total == 7)
    }

    @Test
    func invocationsHaveMinimumLevels() throws {
        func names(_ level: Int) throws -> [String] {
            try sheet(character([("warlock", level)])).choices
                .first { $0.name == "Eldritch Invocations" }?.options.map { $0.name } ?? []
        }
        #expect(try !names(1).contains("Agonizing Blast"))
        #expect(try names(2).contains("Agonizing Blast") && !names(2).contains("Witch Sight"))
        #expect(try names(15).contains("Witch Sight"))
    }

    @Test
    func casters() throws {
        let cleric = try character(
            [("cleric", 5)],
            abilities: [.wis: 16],
            answers: ["feature/cleric-subclass#subclass": ["srd:subclass/life-domain"]],
        )
        let clericSheet = sheet(cleric)
        #expect(clericSheet.spells.map { $0.name } == [
            "Bless",
            "Cure Wounds",
            "Lesser Restoration",
            "Spiritual Weapon",
            "Beacon of Hope",
            "Revivify",
        ])
        #expect(clericSheet.spellSlots.map { $0.maximum } == [4, 3, 2])
        let prepared = clericSheet.choices.first { $0.name == "Prepared Cleric Spells" }
        #expect(prepared?.count == 8)

        let warlock = try character(
            [("warlock", 11)],
            abilities: [.cha: 18],
            answers: ["feature/mystic-arcanum#arcanum-6": ["srd:spell/eyebite"]],
        )
        let arcanum = sheet(warlock).spells.first { $0.name == "Eyebite" }
        #expect(arcanum?.castings.filter { $0.isAvailable }.map { $0.id }
            == ["srd:feature/mystic-arcanum#arcanum-6"])
    }

    /// Each as "class level name", with a star if it's always prepared.
    private func given(_ character: PlayerCharacter) -> [String] {
        sheet(character).givenSpells.map {
            let owner = $0.characterClass?.nameFromID ?? $0.source.name
            return "\(owner) \($0.level) \($0.name)\($0.isAlwaysPrepared ? "*" : "")"
        }
    }

    @Test
    func givenSpells() throws {
        var character = try character(
            [("cleric", 3), ("paladin", 3), ("druid", 3), ("warlock", 2)],
            race: "tiefling",
            answers: [
                "feature/cleric-subclass#subclass": ["srd:subclass/life-domain"],
                "feature/cleric-spellcasting#prepared": ["srd:spell/aid"],
                "feature/paladin-subclass#subclass": ["srd:subclass/oath-of-devotion"],
                "feature/druid-subclass#subclass": ["srd:subclass/circle-of-the-land"],
                "feature/druid-subclass#subclass>srd:feature/land-circle-spells#spells": ["coast"],
                "feature/warlock-subclass#subclass": ["srd:subclass/the-fiend"],
                "feature/eldritch-invocations#picks": ["srd:feature/armor-of-shadows"],
            ],
        )
        character.inventory = [carried("magic-item/hat-of-disguise", isAttuned: true)]
        #expect(Set(given(character)) == [
            "Tiefling 1 Thaumaturgy",
            "Tiefling 3 Hellish Rebuke",
            "Tiefling 5 Darkness",
            "Cleric 1 Bless*",
            "Cleric 1 Cure Wounds*",
            "Cleric 3 Lesser Restoration*",
            "Cleric 3 Spiritual Weapon*",
            "Paladin 3 Protection from Evil and Good*",
            "Paladin 3 Sanctuary*",
            "Druid 3 Mirror Image*",
            "Druid 3 Misty Step*",
            "Warlock 2 Mage Armor",
        ])
    }

    @Test
    func multiclass() throws {
        let bard = try character([("fighter", 1), ("bard", 5)], abilities: [.cha: 16])
        let sheet = sheet(bard)
        #expect(!sheet.abilities[5].isSaveProficient && sheet.abilities[0].isSaveProficient)
        #expect(sheet.choices.filter { $0.name.hasSuffix("Skills") }.map { $0.count } == [1, 2])
        #expect(sheet.skills.first { $0.id == .arcana }?.bonus.total == 1)
        let inspiration = sheet.resources.first { $0.name == "Bardic Inspiration" }
        #expect(inspiration?.recovery.map { $0.on } == [.shortRest, .longRest])
        let early = try character([("bard", 4)])
        #expect(self.sheet(early).resources.first { $0.name == "Bardic Inspiration" }?.recovery.count
            == 1)
    }

    @Test
    func dragonbornBreath() throws {
        let dragonborn = try character(
            [("fighter", 5)],
            race: "dragonborn",
            abilities: [.con: 14],
            answers: ["feature/draconic-ancestry#dragon": ["silver"]],
        )
        let sheet = sheet(dragonborn)
        let breath = try #require(sheet.actions.first { $0.name == "Breath Weapon" })
        #expect(breath.damage[0].amount.string == "2d6" && breath.damage[0].type == .cold)
        #expect(breath.save?.dc == 13 && breath.isAvailable && sheet.resistances == [.cold])
    }
}
