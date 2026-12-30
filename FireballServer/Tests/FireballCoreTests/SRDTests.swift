import Foundation
import Testing
@testable import FireballCore

/// Checks the bundled SRD as characters use it.
struct SRDTests {
    private let content = Content(srd: ContentStore.srd)

    private static let classes = [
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
    ]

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

    @Test(arguments: classes)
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
                    && !$0.contains("already have Grappler") && !$0.contains(" needs ")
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

    @Test
    func maceOfSmitingAgainstConstructs() throws {
        var fighter = try character([("fighter", 5)], abilities: [.str: 16, .dex: 18])
        fighter.inventory = [carried("magic-item/mace-of-smiting")]
        let action = try #require(sheet(fighter).actions.first { $0.name.contains("Construct") })
        #expect(action.toHit?.total == 9)
        #expect(action.damage.map { $0.amount.string } == ["1d6 + 6"])
    }

    /// Being good at spells doesn't matter for these.
    @Test
    func itemAttacksIgnoreSpellcasting() throws {
        var wizard = try character([("wizard", 5)], abilities: [.str: 12, .int: 18])
        wizard.inventory = [carried("magic-item/rod-of-lordly-might", isAttuned: true), carried("gear/acid-vial")]
        let actions = sheet(wizard).actions
        let rod = try #require(actions.first { $0.name == "Rod of Lordly Might" })
        #expect(rod.toHit?.total == 7)
        #expect(rod.damage.map { $0.amount.string } == ["1d6 + 4"])
        let acid = try #require(actions.first { $0.name == "Acid (vial)" })
        #expect(acid.damage.map { $0.amount.string } == ["2d6"])
    }

    /// They can still be picked, as feats can.
    @Test
    func invocationsHavePrerequisites() throws {
        func warnings(_ invocations: [String], pact: String, cantrip: String) throws -> [String] {
            try sheet(character([("warlock", 5)], answers: [
                "feature/pact-boon#picks": ["srd:feature/pact-of-the-\(pact)"],
                "feature/pact-magic#cantrips": ["srd:spell/\(cantrip)"],
                "feature/eldritch-invocations#picks": invocations.map { "srd:feature/\($0)" },
            ])).warnings.filter { $0.contains(" needs ") }
        }
        let picks = ["thirsting-blade", "agonizing-blast", "beast-speech"]
        #expect(try warnings(picks, pact: "blade", cantrip: "eldritch-blast") == [])
        #expect(try warnings(picks, pact: "tome", cantrip: "chill-touch") == [
            "Thirsting Blade needs Pact of the Blade",
            "Agonizing Blast needs Eldritch Blast",
        ])
    }

    // MARK: - Growth

    private func lines(_ growth: [Sheet.Growth]) -> [String] {
        growth.map { "\($0.level) \($0.name): \($0.from.string) → \($0.to.string)" }
    }

    /// Every value that a feature has at 20 is where its lines lead, and lower
    /// levels have the lines up to them.
    @Test(arguments: classes)
    func featuresGrow(name: String) throws {
        let id = EntryID(trusted: "srd:class/\(name)")
        let full = fill(try character([(name, 20)], race: "dragonborn"), seed: 1)
        let sheet = sheet(full)
        let growth = sheet.growth
        #expect(Set(lines(growth)).count == growth.count)
        #expect(growth.allSatisfy { $0.to.average > $0.from.average })

        // What the SRD's classes call how much there is to pick.
        let forChoices: Set = ["slot-level", "cantrips-known", "spells-known", "count", "picks-known"]
        let ownFeatures = sheet.features.filter { $0.characterClass == id }
        for feature in ownFeatures {
            for scaling in content.entries[feature.id]?.scaling ?? [] {
                let own = growth.filter {
                    $0.source.id == feature.id && $0.name.contains(scaling.name)
                }
                // `choiceCountsGrow` checks those.
                guard !forChoices.contains(scaling.id.string) else { continue }
                let starts = scaling.values.keys.sorted().filter { $0 > feature.level }
                #expect(own.map { $0.level } == starts, "\(feature.name): \(scaling.name)")
                #expect(own.allSatisfy { $0.characterClass == id })
                for (line, next) in zip(own, own.dropFirst()) { #expect(line.to == next.from) }
                if let last = own.last, let value = starts.last.flatMap({ scaling.values[$0] }) {
                    #expect(last.to.string == value.string)
                }
            }
        }

        for level in 1..<20 {
            var lower = full
            lower.classes[0].level = level
            let sheet = self.sheet(lower)
            let ids = Set(sheet.features.map { $0.id } + sheet.spells.map { $0.id })
            let expected = growth.filter { $0.level <= level && ids.contains($0.source.id) }
            #expect(Set(lines(sheet.growth)) == Set(lines(expected)), "level \(level)")
        }
    }

    @Test
    func growthLines() throws {
        let monk = try sheet(character([("monk", 6)])).growth
        #expect(lines(monk) == ["5 Martial Arts: 1d4 → 1d6", "6 Unarmored Movement: 10 → 15"])
        let barbarian = try sheet(character([("barbarian", 9)])).growth
        #expect(lines(barbarian) == [
            "3 Rages: 2 → 3",
            "6 Rages: 3 → 4",
            "9 Rage Damage: 2 → 3",
        ])
        let fighter = try sheet(character([("fighter", 11)])).growth
        #expect(lines(fighter) == ["11 Extra Attack (Attacks): 2 → 3"])
    }

    /// There's a line at exactly the levels where a choice that the character
    /// already had gets more picks, except for counts from more than one value.
    @Test(arguments: classes)
    func choiceCountsGrow(name: String) throws {
        let id = EntryID(trusted: "srd:class/\(name)")
        let full = fill(try character([(name, 20)]), seed: 1)
        let growth = sheet(full).growth
        var expected: [String] = []
        var before: [ChoiceKey: Int] = [:]
        for level in 1...20 {
            var lower = full
            lower.classes[0].level = level
            let choices = sheet(lower).choices.filter { $0.characterClass == id }
            for choice in choices {
                let formula = content.entries[choice.source.id]?.allGrants.compactMap { grant in
                    switch grant {
                    case .choice(let own) where own.name == choice.name: own.count.string
                    default: nil
                    }
                }.first
                guard
                    let old = before[choice.id],
                    old != choice.count,
                    formula?.hasPrefix("scale(") == true
                else { continue }
                expected.append("\(level) \(choice.name): \(old) → \(choice.count)")
            }
            before = Dictionary(uniqueKeysWithValues: choices.map { ($0.id, $0.count) })
        }
        let names = Set(sheet(full).choices.map { $0.name })
        #expect(lines(growth.filter { names.contains($0.name) }).sorted() == expected.sorted())
        #expect(!growth.contains { $0.name.contains("spell level") })
    }

    @Test
    func growthHasChoices() throws {
        let bard = try sheet(character([("bard", 5)])).growth
        #expect(lines(bard) == [
            "5 Bardic Inspiration Die: 1d6 → 1d8",
            "4 Bard Cantrips: 2 → 3",
            "2 Bard Spells: 4 → 5",
            "3 Bard Spells: 5 → 6",
            "4 Bard Spells: 6 → 7",
            "5 Bard Spells: 7 → 8",
        ])
        let rogue = try sheet(character([("rogue", 6)])).growth
        #expect(lines(rogue).contains("6 Expertise: 2 → 4"))
        // One value for two choices.
        let ranger = try sheet(character([("ranger", 6)])).growth
        #expect(lines(ranger).contains("6 Favored Enemy: 1 → 2"))
        #expect(lines(ranger).contains("6 Languages: 1 → 2"))
        // Prepared spells go by an ability too.
        let cleric = try sheet(character([("cleric", 20)])).growth
        #expect(lines(cleric).sorted() == [
            "10 Cleric Cantrips: 4 → 5",
            "18 Channel Divinity: 2 → 3",
            "4 Cleric Cantrips: 3 → 4",
            "6 Channel Divinity: 1 → 2",
        ])
    }

    // MARK: - Spellcasting

    /// The class's own spells use the same numbers.
    @Test(arguments: classes)
    func spellcastingMatchesSpells(name: String) throws {
        let id = EntryID(trusted: "srd:class/\(name)")
        for level in [1, 2, 5, 20] {
            let empty = try character([(name, level)])
            let sheet = sheet(fill(empty, seed: 2))
            #expect(sheet.spellcasting.map { $0.source.id }
                == (sheet.spellSlots.isEmpty ? [] : [id]))
            #expect(self.sheet(empty).spellcasting.count == sheet.spellcasting.count)
            guard let spellcasting = sheet.spellcasting.first else { continue }
            let picked = Set(sheet.choices.filter { $0.characterClass == id }.flatMap { $0.answer })
            let actions = sheet.spells.filter { picked.contains($0.id.string) }
                .flatMap { $0.castings }.flatMap { $0.actions }
            for action in actions {
                if let toHit = action.toHit { #expect(toHit == spellcasting.attack) }
                // Contact Other Plane's is always 15.
                if let save = action.save, action.source.name != "Contact Other Plane" {
                    #expect(save.dc == spellcasting.saveDC.total, "\(action.source.name)")
                }
            }
        }
    }

    /// Spells that use their own ability, such as a high elf's cantrip.
    @Test
    func spellcastingListsARaceWithItsOwnAbility() throws {
        let answers = [
            "race/elf#subrace": ["srd:subrace/high-elf"],
            "race/elf#subrace>srd:subrace/high-elf#cantrip-1": ["srd:spell/fire-bolt"],
        ]
        let paladin = try sheet(character(
            [("paladin", 9)],
            race: "elf",
            abilities: [.cha: 18, .int: 14],
            answers: answers,
        ))
        #expect(paladin.spellcasting.map { $0.source.id.string }
            == ["srd:class/paladin", "srd:subrace/high-elf"])
        #expect(paladin.spellcasting.map { $0.ability } == [.cha, .int])
        let fireBolt = try #require(paladin.spells.first { $0.id.string == "srd:spell/fire-bolt" })
        let toHit = fireBolt.castings.flatMap { $0.actions }.compactMap { $0.toHit }
        #expect(toHit.map { $0.total } == [paladin.spellcasting[1].attack.total])

        let wizard = try sheet(character([("wizard", 1)], race: "elf", answers: answers))
        #expect(wizard.spellcasting.map { $0.source.id.string } == ["srd:class/wizard"])
    }

    /// Such as a monk's Ki save DC. Those that use a spellcasting ability are
    /// in `spellcasting` instead.
    @Test
    func featureDCsGoByClass() throws {
        let monk = try sheet(character(
            [("monk", 17)],
            race: "dragonborn",
            abilities: [.wis: 16, .con: 14],
            answers: [
                "feature/monk-subclass#subclass": ["srd:subclass/way-of-the-open-hand"],
                "feature/draconic-ancestry#dragon": ["red"],
            ],
        ))
        #expect(monk.featureDCs.map { "\($0.name) \($0.dc)" } == ["Breath Weapon 16", "Monk 17"])
        #expect(Set(monk.featureDCs[1].sources.map { $0.name })
            == ["Stunning Strike", "Open Hand Technique", "Quivering Palm"])

        let cleric = try sheet(character([("cleric", 5)]))
        #expect(cleric.actions.contains { $0.save != nil } && cleric.featureDCs.isEmpty)
    }

    private func slotLines(_ classes: [(String, Int)]) throws -> [String] {
        try sheet(character(classes)).slotGrowth.map { growth in
            let changes = growth.changes.map { "\($0.slotLevel): \($0.from) → \($0.to)" }
            return "\(growth.level) \(growth.isPact ? "pact " : "")\(changes.joined(separator: ", "))"
        }
    }

    @Test
    func slotsGrow() throws {
        #expect(try slotLines([("bard", 4)]) == ["2 1: 2 → 3", "3 1: 3 → 4, 2: 0 → 2", "4 2: 2 → 3"])
        #expect(try slotLines([("paladin", 5)]) == ["3 1: 2 → 3", "5 1: 3 → 4, 2: 0 → 2"])
        #expect(try slotLines([("warlock", 12)]) == [
            "2 pact 1: 1 → 2",
            "3 pact 1: 2 → 0, 2: 0 → 2",
            "5 pact 2: 2 → 0, 3: 0 → 2",
            "7 pact 3: 2 → 0, 4: 0 → 2",
            "9 pact 4: 2 → 0, 5: 0 → 2",
            "11 pact 5: 2 → 3",
        ])
        #expect(try slotLines([("fighter", 20)]) == [])
        // Only Pact Magic is separate from the others.
        #expect(try slotLines([("bard", 3), ("wizard", 3)]) == [])
        #expect(try slotLines([("bard", 2), ("warlock", 2)]) == ["2 pact 1: 1 → 2", "2 1: 2 → 3"])
    }

    /// At every level, the changes so far add up to the slots there are.
    @Test(arguments: classes)
    func slotGrowthAddsUp(name: String) throws {
        for level in 1...20 {
            let sheet = try sheet(character([(name, level)]))
            var counts: [Int: Int] = [:]
            for growth in sheet.slotGrowth {
                for change in growth.changes {
                    if let count = counts[change.slotLevel] { #expect(count == change.from) }
                    counts[change.slotLevel] = change.to
                }
            }
            let slots = Dictionary(uniqueKeysWithValues: sheet.spellSlots.map { ($0.level, $0.maximum) })
            for (slotLevel, count) in counts {
                #expect(slots[slotLevel, default: 0] == count, "\(name) \(level), slot \(slotLevel)")
            }
        }
    }

    /// Classes go by their own level, and races by the character's.
    @Test
    func growthWithSeveralClasses() throws {
        let both = try sheet(character([("rogue", 5), ("monk", 5)], race: "dragonborn"))
        let race = both.growth.filter { $0.characterClass == nil }
        #expect(lines(race) == ["6 Breath Weapon: 2d6 → 3d6"])
        let monk = both.growth.filter { $0.characterClass?.nameFromID == "Monk" }
        #expect(lines(monk) == ["5 Martial Arts: 1d4 → 1d6"])
        let rogue = both.growth.filter { $0.characterClass?.nameFromID == "Rogue" }
        #expect(lines(rogue) == ["3 Sneak Attack: 1d6 → 2d6", "5 Sneak Attack: 2d6 → 3d6"])
    }

    /// A cantrip goes by the character's level, which isn't its class's here.
    @Test
    func cantripsGrowWithOneClass() throws {
        let answers = ["feature/wizard-spellcasting#cantrips": ["srd:spell/fire-bolt"]]
        func growth(_ classes: [(String, Int)]) throws -> [String] {
            lines(try sheet(character(classes, answers: answers)).growth)
                .filter { $0.contains("Fire Bolt") }
        }
        #expect(try growth([("wizard", 5)]) == ["5 Fire Bolt (Damage): 1d10 → 2d10"])
        #expect(try growth([("wizard", 5), ("fighter", 1)]) == [])
    }

    // MARK: - Items

    /// `Charges` alone doesn't say whose they are.
    @Test
    func resourceNamesSayWhatTheyAreFor() throws {
        for entry in content.entries.values {
            guard entry.details.item != nil else { continue }
            let names = entry.allGrants.compactMap { grant -> String? in
                guard case .resource(let resource) = grant else { return nil }
                return resource.name
            }
            guard !names.isEmpty else { continue }
            var character = try character([("fighter", 20)])
            var item = PlayerCharacter.InventoryItem(
                id: UUID(),
                item: entry.id,
                base: nil,
                quantity: 1,
                isEquipped: true,
                isAttuned: true,
            )
            if case .variant(let variant) = entry.details {
                item.base = content.entries.values.first { variant.bases.matches($0) }?.id
            }
            character.inventory = [item]
            let sheet = sheet(character)
            let resources = sheet.resources.filter { $0.sources.contains { $0.id == entry.id } }
            #expect(resources.count == names.count)
            for (resource, name) in zip(resources, names) {
                let isNamed = name.split(separator: " ").first
                    == entry.name.split(separator: " ").first
                #expect(resource.name == (isNamed ? name : "\(entry.name): \(name)"))
            }
            for cost in sheet.actions.filter({ $0.source.id == entry.id }).flatMap({ $0.costs }) {
                #expect(cost.name == resources.first { $0.id == cost.resource }?.name)
            }
        }
    }

    @Test(arguments: [
        ("Shadow Mantle", "Charges", "", "Shadow Mantle: Charges"),
        ("Shadow Mantle", "Shadow Charges", "", "Shadow Charges"),
        ("Shadow Mantle", "Points", #", "pool": {"key": "p", "combining": "sum"}"#, "Points"),
    ])
    func itemResourceNames(item: String, name: String, pool: String, shown: String) throws {
        let entries = try StrictJSON.decode([Entry].self, data: Data("""
        [{"id": "mantle", "name": "\(item)", "text": "", "details": {"kind": "gear"},
          "grants": [{"type": "resource", "id": "uses", "name": "\(name)", "maximum": "3",
                      "recovery": []\(pool)}]}]
        """.utf8))
        var srd = ContentStore.srd
        srd.entries += entries
        var character = try character([("fighter", 1)])
        // Something else can spend it, even without the item.
        character.grants = try SheetWorld.grants("""
        {"type": "action", "id": "spend", "name": "Spend", "activation": "action",
         "costs": [{"resource": "mantle#uses", "amount": "1"}]}
        """)
        let content = Content(srd: srd)
        func cost(_ sheet: Sheet) -> Sheet.Action.Cost? {
            sheet.actions.first { $0.name == "Spend" }?.costs.first
        }
        let without = cost(Sheet.derive(character: character, content: content))
        #expect(without?.isMissing == true)
        // A pool's ID doesn't say what it was called.
        if pool.isEmpty { #expect(without?.name == shown) }

        character.add(item: "mantle")
        let sheet = Sheet.derive(character: character, content: content)
        #expect(sheet.resources.contains { $0.name == shown })
        #expect(cost(sheet)?.name == shown)
    }

    @Test(arguments: classes)
    func featuresKeepTheirResourceNames(name: String) throws {
        for resource in sheet(fill(try character([(name, 20)]), seed: 1)).resources {
            let names = resource.sources.compactMap { content.entries[$0.id] }.flatMap { entry in
                entry.allGrants.compactMap { grant -> String? in
                    guard case .resource(let resource) = grant else { return nil }
                    return resource.name
                }
            }
            #expect(names.contains(resource.name))
        }
    }

    /// These say that they have the effect of a spell.
    @Test(arguments: [
        ("potion-of-speed", "haste", "hastened-effect"),
        ("potion-of-gaseous-form", "gaseous-form", "gaseous-form-effect"),
        ("potion-of-growth", "enlarge-reduce", "enlarged-effect"),
        ("potion-of-diminution", "enlarge-reduce", "reduced-effect"),
        ("potion-of-heroism", "bless", "bless-effect"),
    ])
    func potionsMatchTheirSpells(potion: String, spell: String, effect: String) throws {
        let item = try #require(content.entries[EntryID(trusted: "srd:magic-item/\(potion)")])
        let effects = item.grants.compactMap { leveled -> Effect? in
            guard case .effect(let effect) = leveled.grant else { return nil }
            return effect
        }
        let reference = try PartReference(string: "srd:spell/\(spell)#\(effect)")
        #expect(effects.map { $0.grants } == [content.effect(reference)?.effect.grants])
        let isTurnedOn = item.grants.contains { leveled in
            guard case .action(let action) = leveled.grant else { return false }
            return action.consumesItem && action.effect?.part == effects.first?.id
        }
        #expect(isTurnedOn)
    }

    @Test
    func potionOfSpeedDoublesSpeed() throws {
        var character = try character([("fighter", 5)])
        character.inventory = [carried("magic-item/potion-of-speed")]
        #expect(sheet(character).speed.total == 30 && sheet(character).armorClass.total == 10)
        character.activeEffects = [
            try PartReference(string: "srd:magic-item/potion-of-speed#hastened-effect"),
        ]
        #expect(sheet(character).speed.total == 60 && sheet(character).armorClass.total == 12)
    }

    // MARK: - Attacks and spells

    /// The page lists actions with `toHit` under Attacks too.
    @Test
    func actionsThatAttackSayTheirRange() throws {
        var character = try character([("wizard", 5)])
        character.inventory = ["ring-of-the-ram", "feather-token-whip"].map {
            carried("magic-item/\($0)", isAttuned: true)
        } + [carried("weapon/dagger")]
        let sheet = sheet(character)
        let attacks = sheet.actions.filter { $0.toHit != nil }
        let ranges = Dictionary(uniqueKeysWithValues: attacks.map { ($0.name, $0.attackRange) })
        #expect(ranges["Ring of the Ram"] == .ranged)
        #expect(ranges["Feather Token, Whip"] == .melee)
        #expect(sheet.actions.allSatisfy { ($0.toHit == nil) == ($0.attackRange == nil) })
        let ram = try #require(attacks.first { $0.name == "Ring of the Ram" })
        #expect(ram.toHit?.total == 7 && ram.damage[0].amount.string == "2d10")
        #expect(ram.costs.map { $0.name } == ["Ring of the Ram: Charges"])
        #expect(ram.costs[0].maximumAmount == 3)
    }

    /// An unprepared ritual only lists effects that are on, or alternatives.
    @Test
    func ritualsListTheirAlternatives() throws {
        func grants(_ ids: [String]) -> String {
            ids.map {
                """
                {"type": "effect", "id": "\($0)", "name": "\($0)", "grants": []},
                {"type": "action", "id": "cast-\($0)", "name": "\($0)", "activation": "action",
                 "effect": "\($0)"}
                """
            }.joined(separator: ", ")
        }
        func cast(_ ids: [String]) throws -> [Bool] {
            var world = try SheetWorld(place: .spellInBook, grants: grants(ids))
            try world.apply(.cast(.init(
                spell: SheetWorld.target,
                casting: "ritual",
                healing: nil,
            )))
            return world.sheet().effects.filter { $0.source.id == SheetWorld.target }
                .map { $0.isActive }
        }
        #expect(try cast(["bear"]) == [true])
        #expect(try cast(["bear", "cat"]) == [false, false])
    }

    /// Those with alternatives leave it to the player, who can turn on any.
    @Test(arguments: [
        ("enhance-ability", 6, 0),
        ("enlarge-reduce", 2, 0),
        ("haste", 1, 1),
        ("bestow-curse", 0, 0),
    ])
    func castingTurnsOnTheOnlyEffect(spell: String, listed: Int, active: Int) throws {
        let id = EntryID(trusted: "srd:spell/\(spell)")
        var character = try character([("wizard", 9)])
        character.grants = try SheetWorld.grants(#"{"type": "entry", "entry": "\#(id.string)"}"#)
        func effects() -> [Sheet.Effect] { sheet(character).effects.filter { $0.source.id == id } }
        let cast = CharacterChange.cast(.init(spell: id, casting: "slot-4", healing: nil))
        try cast.apply(to: &character, content: content)
        #expect(effects().count == listed && effects().count { $0.isActive } == active)
        #expect(character.spellSlotsUsed == [4: 1])

        // Casting it again doesn't change what the player turned on.
        guard let first = effects().first else { return }
        try CharacterChange.setEffect(.init(effect: first.id, isActive: true))
            .apply(to: &character, content: content)
        try cast.apply(to: &character, content: content)
        #expect(effects().filter { $0.isActive }.map { $0.id } == [first.id])
    }
}
