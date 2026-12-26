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
                $0.answer.count < $0.count
            }
            guard !open.isEmpty else { break }
            // The pickiest first, so that others don't use up its options.
            for choice in open.sorted(by: { $0.options.count < $1.options.count }) {
                let options = choice.options.map { $0.value }
                // The background already gives this feat.
                let taken = Set(character.answers.values.joined())
                    .union(["srd:feat/savage-attacker"])
                    .subtracting(["srd:feat/ability-score-improvement"])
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
        species: String = "human",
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
        character.species = EntryID(trusted: "srd:species/\(species)")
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
        let species = [
            "dragonborn",
            "dwarf",
            "elf",
            "gnome",
            "goliath",
            "halfling",
            "human",
            "orc",
            "tiefling",
        ]
        for level in 1...20 {
            let empty = try character([(name, level)], species: species[level % species.count])
            let sheet = sheet(fill(empty, seed: level))
            #expect(sheet.warnings == [], "level \(level)")
            for choice in sheet.choices {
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
        #expect(sheet.attacks.map { $0.damage.amount.string } == ["1d8 + 3", "1d8 + 3"])
        #expect(sheet.attacksPerAction == 2)
        let deflect = sheet.actions.first { $0.name == "Deflect Attacks" }
        #expect(deflect?.roll?.string == "1d10 + 8")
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
            "Aid",
            "Lesser Restoration",
            "Mass Healing Word",
            "Revivify",
        ])
        #expect(clericSheet.spellSlots.map { $0.maximum } == [4, 3, 2])
        let prepared = clericSheet.choices.first { $0.name == "Prepared Cleric Spells" }
        #expect(prepared?.count == 9)

        let warlock = try character(
            [("warlock", 11)],
            abilities: [.cha: 18],
            answers: ["feature/mystic-arcanum#arcanum-6": ["srd:spell/eyebite"]],
        )
        let arcanum = sheet(warlock).spells.first { $0.name == "Eyebite" }
        #expect(arcanum?.castings.filter { $0.isAvailable }.map { $0.id }
            == ["srd:feature/mystic-arcanum#arcanum-6"])
    }

    @Test
    func multiclass() throws {
        let bard = try character([("fighter", 1), ("bard", 5)], abilities: [.cha: 16])
        let sheet = sheet(bard)
        #expect(!sheet.abilities[5].isSaveProficient && sheet.abilities[0].isSaveProficient)
        #expect(sheet.choices.filter { $0.name == "Skill Proficiencies" }.map { $0.count } == [1, 2])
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
            species: "dragonborn",
            abilities: [.con: 14],
            answers: ["feature/draconic-ancestry#dragon": ["silver"]],
        )
        let sheet = sheet(dragonborn)
        let breath = try #require(sheet.actions.first { $0.name == "Breath Weapon" })
        #expect(breath.damage[0].amount.string == "2d10" && breath.damage[0].type == .cold)
        #expect(breath.save?.dc == 13 && breath.isAvailable && sheet.resistances == [.cold])
    }
}
