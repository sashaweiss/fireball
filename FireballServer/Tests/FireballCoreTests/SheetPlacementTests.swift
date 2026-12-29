import Foundation
import Testing
@testable import FireballCore

/// The kinds of `Grant`. A new one has to be added here, and then to
/// `SheetPlacementTests.samples`.
private enum GrantKind: String, CaseIterable {
    case modifier
    case abilityIncrease
    case spellList
    case proficiency
    case expertise
    case resistance
    case immunity
    case conditionImmunity
    case rollMode
    case rollBonus
    case rollMinimum
    case hitDamage
    case spellBonus
    case unarmedStrike
    case weaponAbility
    case resource
    case action
    case effect
    case spell
    case infusion
    case entry
    case choice
    case prose

    init(_ grant: Grant) {
        self = switch grant {
        case .modifier: .modifier
        case .abilityIncrease: .abilityIncrease
        case .spellList: .spellList
        case .proficiency: .proficiency
        case .expertise: .expertise
        case .resistance: .resistance
        case .immunity: .immunity
        case .conditionImmunity: .conditionImmunity
        case .rollMode: .rollMode
        case .rollBonus: .rollBonus
        case .rollMinimum: .rollMinimum
        case .hitDamage: .hitDamage
        case .spellBonus: .spellBonus
        case .unarmedStrike: .unarmedStrike
        case .weaponAbility: .weaponAbility
        case .resource: .resource
        case .action: .action
        case .effect: .effect
        case .spell: .spell
        case .infusion: .infusion
        case .entry: .entry
        case .choice: .choice
        case .prose: .prose
        }
    }
}

/// Every kind of grant shows on the sheet, wherever the builder lets it be. These
/// compare sheets with and without one.
struct SheetPlacementTests {
    /// Without the closing brace, so that tests can add to them.
    private static let samples = [
        #"{"type": "modifier", "stat": "armorClass", "operation": "add", "amount": "1""#,
        #"{"type": "abilityIncrease", "id": "x", "amount": 1, "ability": "str""#,
        #"{"type": "spellList", "tag": "host-list", "spells": ["missile"]"#,
        #"{"type": "proficiency", "proficiency": "tool.Drum""#,
        #"{"type": "expertise", "proficiency": "skill.athletics""#,
        #"{"type": "resistance", "damageType": "fire""#,
        #"{"type": "immunity", "damageType": "cold""#,
        #"{"type": "conditionImmunity", "condition": "charmed""#,
        #"{"type": "rollMode", "on": "skill.stealth", "mode": "advantage""#,
        #"{"type": "rollBonus", "on": "savingThrow.all", "amount": "1d4""#,
        #"{"type": "rollMinimum", "on": "skill.athletics", "minimum": 10"#,
        #"{"type": "hitDamage", "amount": "1d6", "damageType": "fire", "attacks": ["melee"]"#,
        #"{"type": "spellBonus", "damage": "2""#,
        #"{"type": "unarmedStrike", "damage": "1d8", "abilities": []"#,
        #"{"type": "weaponAbility", "weapons": [], "abilities": ["cha"]"#,
        #"{"type": "resource", "id": "x", "name": "Uses", "maximum": "3", "recovery": []"#,
        #"{"type": "action", "id": "x", "name": "Act", "activation": "action", "roll": "1d6""#,
        #"{"type": "effect", "id": "x", "name": "Glow", "grants": []"#,
        #"{"type": "spell", "id": "x", "spell": "missile", "costs": []"#,
        #"{"type": "infusion", "items": ["thing"]"#,
        #"{"type": "entry", "entry": "extra""#,
        #"{"type": "entry", "entry": "missile""#,
        """
        {"type": "choice", "id": "x", "name": "Pick", "count": "1",
         "from": {"type": "proficiencies", "proficiencies": ["skill.arcana"]}
        """,
        #"{"type": "prose", "text": "Remember this.""#,
    ]

    private static let consumable = """
    {"type": "action", "id": "x", "name": "Drink", "activation": "action", "consumesItem": true
    """

    /// Why something deliberately doesn't show.
    private static func exception(
        _ place: Place,
        _ nesting: Nesting,
        _ kind: GrantKind,
        isConsumable: Bool,
    ) -> String? {
        switch (place, nesting) {
        case (.spellInBook, .direct) where kind == .effect:
            "a spell's effect is only listed while it's prepared or on"
        case (.spellFromItem, .direct), (.spellInBook, .direct):
            switch kind {
            case .action, .effect, .prose: nil
            default: "only having the spell prepared gives what isn't part of casting it"
            }
        case (.itemInPack, .direct):
            switch kind {
            case .effect, .prose: nil
            case .action where isConsumable: nil
            default: "it has to be equipped"
            }
        case (.itemInPack, .option), (.itemInPack, .effectInOption): "it has to be equipped"
        default: nil
        }
    }

    /// What should show but doesn't.
    private static func knownIssue(_ place: Place, _ nesting: Nesting) -> String? {
        switch (place, nesting) {
        // In a spellbook, the effect is on already.
        case (.spellFromItem, .option), (.spellFromItem, .effectInOption),
             (.spellInBook, .option):
            "a spell's choices are only offered if it's prepared"
        default: nil
        }
    }

    private static func kind(_ sample: String) throws -> GrantKind {
        GrantKind(try SheetWorld.grants(sample + "}")[0].grant)
    }

    private static func isAllowed(_ kind: GrantKind, in place: Place) -> Bool {
        switch kind {
        case .abilityIncrease: place.kind == .race || place.kind == .subrace
        default: true
        }
    }

    // MARK: - Places

    @Test
    func samplesCoverEveryKind() throws {
        #expect(try Set(Self.samples.map { try Self.kind($0) }) == Set(GrantKind.allCases))
    }

    @Test(arguments: Place.all)
    func grantsShowEverywhere(place: Place) throws {
        var hidden: Set<String> = []
        var expected: Set<String> = []
        for nesting in Nesting.allCases {
            // Others only put effects on the character.
            let inEffect: [Nesting] = [.effect, .effectInEffect, .optionInEffect]
            if place == .fromOthers, !inEffect.contains(nesting) { continue }
            let without = try sheet(place: place, grants: nesting.wrap(""))
            for sample in Self.samples + (place.isItem ? [Self.consumable] : []) {
                let kind = try Self.kind(sample)
                guard Self.isAllowed(kind, in: place) else { continue }
                let canLimit = try SheetWorld.grants(sample + "}")[0].grant.situationalUse != nil
                for ending in ["}"] + (canLimit ? [#", "isSituational": true}"#] : []) {
                    let name = "\(place.testDescription) \(nesting.rawValue): \(sample)\(ending)"
                    let exception = Self.exception(
                        place,
                        nesting,
                        kind,
                        isConsumable: sample == Self.consumable,
                    )
                    if exception != nil || Self.knownIssue(place, nesting) != nil {
                        expected.insert(name)
                    }
                    let with = try sheet(place: place, grants: nesting.wrap(sample + ending))
                    let isShown = switch kind {
                    case .prose: with.showsProse(of: place)
                    default: try with.text != without.text
                    }
                    if !isShown { hidden.insert(name) }
                }
            }
        }
        #expect(hidden.subtracting(expected).sorted() == [], "these don't show")
        #expect(expected.subtracting(hidden).sorted() == [], "these show now")
    }

    /// If it does nothing in the pack, the player has to be able to equip it.
    @Test
    func itemsThatNeedEquippingCanBe() throws {
        let place = Place.itemInPack
        for nesting in Nesting.allCases {
            let without = try sheet(place: place, grants: nesting.wrap("")).text
            for sample in Self.samples + [Self.consumable] {
                guard Self.isAllowed(try Self.kind(sample), in: place) else { continue }
                let sheet = try sheet(place: place, grants: nesting.wrap(sample + "}"))
                let item = sheet.inventory.first { $0.entry == SheetWorld.target }
                let works = try item?.canEquip == true || sheet.text != without
                #expect(works, "\(nesting.rawValue) \(sample)")
            }
        }
    }

    /// Nothing before the level, and then it shows.
    @Test(arguments: Place.all.filter { $0.hasLevels })
    func grantsWaitForTheirLevel(place: Place) throws {
        // The deeper ones work the same way, and this is slow.
        for nesting in [Nesting.direct, .effect, .option] {
            let without = try [2, 3].map {
                try sheet(place: place, grants: nesting.wrap(""), level: $0).text
            }
            for sample in Self.samples {
                guard Self.isAllowed(try Self.kind(sample), in: place) else { continue }
                let grant = nesting.wrap(sample + #", "level": 3}"#)
                let with = try [2, 3].map { try sheet(place: place, grants: grant, level: $0).text }
                // A choice says whether it ever affects ability scores.
                let isInOption = nesting == .option
                if try Self.kind(sample) != .abilityIncrease || !isInOption {
                    #expect(with[0] == without[0], "too early: \(nesting.rawValue) \(sample)")
                }
                #expect(with[1] != without[1], "missing: \(nesting.rawValue) \(sample)")
            }
        }
    }

    // MARK: - Every number, roll, and field

    /// The names of those that change nothing.
    private func hidden(_ grants: [(name: String, json: String)], with other: String = "") throws
        -> [String]
    {
        // A class's save DC is only for its own spells.
        let place = Place.adjustments
        let without = try sheet(place: place, grants: other).text
        return try grants.filter { grant in
            let all = [other, grant.json].filter { !$0.isEmpty }.joined(separator: ", ")
            return try sheet(place: place, grants: all).text == without
        }.map { $0.name }
    }

    @Test
    func everyStatShows() throws {
        for operation in ["add", "atLeast", "set"] {
            let grants = Stat.all.map { stat in
                (name: stat.string, json: """
                {"type": "modifier", "stat": "\(stat.string)", "operation": "\(operation)",
                 "amount": "40"}
                """)
            }
            let hidden = try hidden(grants)
            #expect(hidden == [], "\(operation)")
        }
    }

    @Test
    func everyRollShows() throws {
        for fields in [
            #""type": "rollMode", "mode": "advantage""#,
            #""type": "rollBonus", "amount": "1d4""#,
            #""type": "rollMinimum", "minimum": 10"#,
        ] {
            let grants = D20Test.all.map {
                (name: $0.string, json: "{\(fields), \"on\": \"\($0.string)\"}")
            }
            let hidden = try hidden(grants)
            // Known issue: the sheet has no death saves.
            #expect(hidden == ["deathSave"], "\(fields)")
        }
    }

    @Test
    func everyProficiencyShows() throws {
        let all = Proficiency.standard
            + [.tool("Drum"), .language("Elvish"), .namedWeapon("Longsword")]
        // The character has this one already.
        let others = all.filter { $0.string != "skill.athletics" }
        #expect(try hidden(others.map {
            (name: $0.string, json: #"{"type": "proficiency", "proficiency": "\#($0.string)"}"#)
        }) == [])
        let hidden = try all.filter { proficiency in
            let has = #"{"type": "proficiency", "proficiency": "\#(proficiency.string)"}"#
            let expertise = #"{"type": "expertise", "proficiency": "\#(proficiency.string)"}"#
            return try !self.hidden([(proficiency.string, expertise)], with: has).isEmpty
        }
        // The rest can't have it in the rules.
        #expect(hidden == all.filter {
            switch $0 {
            case .skill, .tool: false
            case .savingThrow, .weapon, .martialWeapons, .namedWeapon, .armor, .language: true
            }
        })
    }

    @Test
    func everyDefenseShows() throws {
        let grants = DamageType.allCases.flatMap { type in
            ["resistance", "immunity"].map { kind in
                ("\(kind) \(type)", #"{"type": "\#(kind)", "damageType": "\#(type.rawValue)"}"#)
            }
        } + StatusCondition.allCases.map {
            ("\($0)", #"{"type": "conditionImmunity", "condition": "\#($0.rawValue)"}"#)
        }
        #expect(try hidden(grants) == [])
    }

    /// Those that the builder has, besides an action's ID, name, and activation.
    private static let actionFields = [
        #""attack": {"kind": "weapon", "range": "melee"}"#,
        #""attack": {"kind": "spell", "range": "ranged"}"#,
        #""attack": {"kind": "unarmed", "range": "melee"}"#,
        #""attack": {"kind": "weapon", "range": "melee", "bonus": "9", "count": "3"}"#,
        #""save": {"ability": "dex", "dc": "spellDC"}"#,
        #""damage": [{"amount": "1d6", "type": "fire"}]"#,
        #""damage": [{"amount": "1d6"}]"#,
        #""healing": {"amount": "1d6"}"#,
        #""healing": {"amount": "1d6", "isTemporary": true}"#,
        #""roll": "1d6""#,
        #""effect": "own""#,
    ]

    /// Those that spells can't have.
    private static let costFields = [
        #""costs": [{"resource": "uses", "amount": "1"}]"#,
        #""costs": [{"resource": "uses", "amount": "1", "maximumAmount": "2"}]"#,
        #""spellSlot": {"minimumLevel": 1}"#,
        #""regains": [{"resource": "uses", "amount": "1"}]"#,
        #""regainsSlots": {"maximumLevel": "2"}"#,
    ]

    @Test(arguments: [
        Place.entry(.classFeature),
        .entry(.gear),
        .entry(.spell),
        .spellFromItem,
        .spellInBook,
    ])
    func everyPartOfAnActionShows(place: Place) throws {
        let isSpell = place.kind == .spell
        let uses = """
        {"type": "resource", "id": "uses", "name": "Uses", "maximum": "3", "recovery": []},
        """
        for nesting in [Nesting.direct, .effect] {
            func sheet(_ field: String) throws -> String {
                let action = """
                {"type": "action", "id": "x", "name": "Act", "activation": "action"\(field)}
                """
                return try self.sheet(
                    place: place,
                    grants: (isSpell ? "" : uses)
                        + #"{"type": "effect", "id": "own", "name": "Own", "grants": []}, "#
                        + nesting.wrap(action),
                ).text
            }
            let without = try sheet("")
            for field in Self.actionFields + (isSpell ? [] : Self.costFields) {
                #expect(try sheet(", " + field) != without, "\(nesting.rawValue) \(field)")
            }
        }
    }

    // MARK: - Helpers

    private func sheet(place: Place, grants: String, level: Int = 5) throws -> Sheet {
        var world = try SheetWorld(place: place, grants: grants, level: level)
        return try world.settle()
    }
}

// MARK: -

extension Sheet {
    /// Everything the player can see, without what's different each time.
    var text: String {
        get throws {
            var text = String(decoding: try StrictJSON.write(self), as: UTF8.self)
            for id in [id] + inventory.map({ $0.id }) {
                text = text.replacingOccurrences(of: id.uuidString, with: "")
            }
            // It says that something isn't showing.
            return text
                .replacingOccurrences(of: #""canEquip" : true"#, with: #""canEquip" : false"#)
        }
    }

    /// Whether the target's reminders are next to something on the sheet.
    fileprivate func showsProse(of place: Place) -> Bool {
        let id = place == .adjustments ? ActiveGrants.ownID : SheetWorld.target
        return prose[id] != nil && (features.contains { $0.id == id }
            || spells.contains { $0.id == id }
            || inventory.contains { $0.entry == id }
            || effects.contains { $0.source.id == id && $0.isApplied })
    }
}
