import Foundation
import Testing
@testable import FireballCore

struct SchemaTests {
    private func json(_ text: String) throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
    }

    private func migrated(_ text: String) throws -> JSONValue? {
        try Schema.migrate(data: Data(text.utf8)).map {
            try JSONDecoder().decode(JSONValue.self, from: $0.data)
        }
    }

    // MARK: - Steps

    @Test
    func appliesOnlyTheStepsNeeded() throws {
        let steps: [Schema.Step] = ["a", "b", "c"].map { name in
            { file in
                guard case .string(let done)? = file["done"] else { return }
                file["done"] = .string(done + name)
            }
        }
        for (version, expected) in [(1, "abc"), (2, "bc"), (3, "c"), (4, "")] {
            var file = try json(#"{"done": ""}"#)
            try Schema.apply(steps, to: &file, from: version)
            #expect(file["done"] == .string(expected))
        }
    }

    @Test
    func changesOnlyOldFiles() throws {
        let old = try #require(try Schema.migrate(data: Data("""
        {"schemaVersion": 1, "name": "Tides", "weight": 0.1, "count": 2, "isOn": true, "x": null}
        """.utf8)))
        #expect(!old.hasNewContents)
        #expect(String(decoding: old.data, as: UTF8.self) == """
        {
          "count" : 2,
          "isOn" : true,
          "name" : "Tides",
          "schemaVersion" : \(Schema.currentVersion),
          "weight" : 0.1,
          "x" : null
        }

        """)
        #expect(try Schema.migrate(data: old.data) == nil)
    }

    @Test
    func rejectsOtherVersions() throws {
        func problem(_ text: String) -> String? {
            do {
                _ = try Schema.migrate(data: Data(text.utf8))
                return nil
            } catch {
                return "\(error)"
            }
        }
        let next = Schema.currentVersion + 1
        #expect(problem(#"{"schemaVersion": \#(next), "name": "Tides", "entries": 5}"#)
            == "Tides was made with a newer version of Fireball. Update Fireball to use it.")
        #expect(problem(#"{"schemaVersion": 1000, "name": 5}"#)
            == "This file was made with a newer version of Fireball. Update Fireball to use it.")
        #expect(problem(#"{"schemaVersion": 0}"#) == "schemaVersion: must be 1 or more")
        #expect(problem(#"{"name": "Tides"}"#) == "schemaVersion: missing")
        #expect(problem("[]") != nil && problem("{") != nil)
    }

    /// Otherwise, every launch would do this again.
    @Test
    func bundledSRDIsCurrent() throws {
        #expect(try Schema.migrate(data: Data(EmbeddedText.srd.utf8)) == nil)
    }

    // MARK: - Version 2

    static let hitDamage: [(old: String, attacks: [String])] = [
        ("", ["melee", "ranged"]),
        (#", "includesUnarmed": false"#, ["melee", "ranged"]),
        (#", "includesUnarmed": true"#, ["melee", "ranged", "unarmed"]),
        (#", "range": null, "includesUnarmed": null"#, ["melee", "ranged"]),
        (#", "range": "melee""#, ["melee"]),
        (#", "range": "melee", "includesUnarmed": true"#, ["melee", "unarmed"]),
        (#", "range": "ranged""#, ["ranged"]),
        // An Unarmed Strike is melee, so it never applied.
        (#", "range": "ranged", "includesUnarmed": true"#, ["ranged"]),
    ]

    @Test(arguments: hitDamage)
    func listsAttacks(old: String, attacks: [String]) throws {
        let grant = #"{"type": "hitDamage", "amount": "2", "ability": "str""#
        let file = try #require(try migrated(
            #"{"schemaVersion": 1, "grants": [\#(grant)\#(old)}]}"#,
        ))
        let list = attacks.map { "\"\($0)\"" }.joined(separator: ", ")
        #expect(try file["grants"] == json(#"[\#(grant), "attacks": [\#(list)]}]"#))
    }

    @Test(arguments: [#""range": "reach""#, #""range": 5"#, #""includesUnarmed": "yes""#, #""attacks": ["melee"]"#])
    func rejectsWhatWasNeverValid(field: String) {
        #expect(throws: ContentError.self) {
            try migrated(#"{"schemaVersion": 1, "grants": [{"type": "hitDamage", \#(field)}]}"#)
        }
    }

    /// Wraps a grant in one of each thing that has others inside it.
    private static let containers = [
        #"{"type": "effect", "id": "e", "name": "E", "grants": [#]}"#,
        """
        {"type": "choice", "id": "c", "name": "C", "count": "1", "from": {"type": "options",
          "options": [{"id": "o", "name": "O", "grants": [#]}]}}
        """,
    ]

    /// Places that hold grants, at up to two levels, with `#` for the grant.
    static let nestings = ["#"] + containers + containers.flatMap { outer in
        containers.enumerated().map { index, inner in
            // IDs are unique within an entry.
            let inner = inner.replacing(#/"id": "(\w)"/#) { "\"id\": \"\($0.output.1)\(index)\"" }
            return outer.replacingOccurrences(of: "#", with: inner)
        }
    }

    private let oldGrant = #"{"type": "hitDamage", "amount": "2", "range": "melee", "includesUnarmed": true}"#

    /// The attacks of all the extra damage in some grants.
    private func attacks(_ grants: [LeveledGrant]) -> [[HitDamage.Attack]] {
        Entry.allGrants(grants).compactMap { grant in
            guard case .hitDamage(let damage) = grant else { return nil }
            return damage.attacks
        }
    }

    @Test(arguments: nestings)
    func findsNestedGrants(nesting: String) throws {
        let grant = nesting.replacingOccurrences(of: "#", with: oldGrant)
        let pack = try Pack.read(data: Data("""
        {"schemaVersion": 1, "id": "tides", "name": "Tides", "entries": [{
          "id": "tides:feat/surge", "name": "Surge", "text": "", "details": {"kind": "feat"},
          "grants": [\(grant), {"type": "resistance", "damageType": "fire"}]}]}
        """.utf8))
        #expect(attacks(pack.entries[0].grants) == [[.melee, .unarmed]])

        var file = try json(String(decoding: exampleFighterData(), as: UTF8.self))
        file["schemaVersion"] = .integer(1)
        file["grants"] = .array([try json(grant)])
        let character = try PlayerCharacter.read(data: StrictJSON.write(file))
        #expect(attacks(character.grants) == [[.melee, .unarmed]])
        #expect(character.schemaVersion == Schema.currentVersion)
    }

    /// What each attack on the sheet gets is what the old rule gave it.
    @Test(arguments: [nil, "str", "dex"], hitDamage)
    func attacksGetTheSameDamage(
        ability: String?,
        old: (old: String, attacks: [String]),
    ) throws {
        var file = try json(String(decoding: exampleFighterData(), as: UTF8.self))
        file["schemaVersion"] = .integer(1)
        let items = ["longsword", "longbow", "dagger"].map { name in
            """
            {"id": "\(UUID())", "item": "srd:weapon/\(name)", "quantity": 1, "isEquipped": true,
              "isAttuned": false}
            """
        }
        file["inventory"] = try json("[\(items.joined(separator: ","))]")
        let only = ability.map { #", "ability": "\#($0)""# } ?? ""
        let grant = #"{"type": "hitDamage", "amount": "1d6", "damageType": "fire"\#(old.old)\#(only)}"#
        file["grants"] = try json("[\(grant)]")
        let character = try PlayerCharacter.read(data: StrictJSON.write(file))
        let sheet = Sheet.derive(character: character, content: Content(srd: ContentStore.srd))

        let range = try json(grant)["range"]
        let includesUnarmed = try json(grant)["includesUnarmed"] == .bool(true)
        for (name, isMelee, isUnarmed, usual) in [
            ("Longsword", true, false, "str"),
            ("Longbow", false, false, "dex"),
            ("Unarmed Strike", true, true, "str"),
        ] {
            let isInRange = switch range {
            case .string("melee"): isMelee
            case .string("ranged"): !isMelee
            default: true
            }
            let expected = (!isUnarmed || includesUnarmed) && isInRange
                && (ability == nil || ability == usual)
            let attack = try #require(sheet.attacks.first { $0.name.hasPrefix(name) })
            #expect(attack.extraDamage.count == (expected ? 1 : 0), "\(name) \(grant)")
        }
    }

    @Test
    func needsAnAttack() throws {
        let error = #expect(throws: ContentError.self) {
            try Pack.read(data: Data("""
            {"schemaVersion": \(Schema.currentVersion), "id": "tides", "name": "Tides",
              "entries": [{"id": "tides:feat/surge", "name": "Surge", "text": "",
                "details": {"kind": "feat"},
                "grants": [{"type": "hitDamage", "amount": "2", "attacks": []}]}]}
            """.utf8))
        }
        #expect(error?.issues == [
            ContentIssue(path: "entries[0].grants[0].attacks", message: "pick at least one"),
        ])
    }
}
