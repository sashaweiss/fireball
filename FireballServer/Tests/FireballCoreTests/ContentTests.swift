import Foundation
import Testing
@testable import FireballCore

struct ContentTests {
    private func fixture(_ name: String) throws -> Data {
        let url = try #require(
            Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"),
        )
        return try Data(contentsOf: url)
    }

    private func entries(_ pack: Pack) -> [EntryID: Entry] {
        Dictionary(uniqueKeysWithValues: pack.entries.map { ($0.id, $0) })
    }

    @Test
    func fixturesRoundTrip() throws {
        let srdData = try fixture("srd-sample")
        let homebrewData = try fixture("homebrew")
        let srd = try PackReader.read(data: srdData)
        let homebrew = try PackReader.read(data: homebrewData, otherEntries: entries(srd))
        #expect(srd.entries.count == 8)

        // Reading what we wrote gives the same JSON, so nothing is lost.
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        for (pack, others) in [(srd, [:]), (homebrew, entries(srd))] {
            let written = try encoder.encode(pack)
            let reread = try PackReader.read(data: written, otherEntries: others)
            #expect(try encoder.encode(reread) == written)
        }
    }

    /// Each edit breaks one field, which must be the one reported.
    @Test(arguments: [
        (#""schemaVersion": 1"#, #""schemaVersion": 2"#, "schemaVersion"),
        (#""name": "Defense""#, #""name": " ""#, "entries[4].name"),
        (#""name": "Defense","#, "", "entries[4].name"),
        (#""id": "srd:rule/sap""#, #""id": "srd:feat/defense""#, "entries[6].id"),
        (#""mastery": "srd:rule/sap""#, #""mastery": "srd:feat/defense""#, "entries[5].details.mastery"),
        (#""versatileDamage""#, #""versatileDamgae""#, "entries[5].details.versatileDamgae"),
        (#""hitDie": 10"#, #""hitDie": 0"#, "entries[0].details.hitDie"),
        (#""level": 3"#, #""level": 10"#, "entries[7].details.level"),
        (#""stat": "armorClass""#, #""stat": "armour""#, "entries[4].grants[0].stat"),
        (#""entry": "srd:feature/second-wind""#, #""entry": "srd:x""#, "entries[0].grants[10].entry"),
        (#""resource": "second-wind""#, #""resource": "x""#, "entries[2].grants[1].costs[0].resource"),
        (#""maximum": "scale(uses)""#, #""maximum": "scale(x)""#, "entries[2].grants[0].maximum"),
        (#""amount": "1d10 + classLevel""#, #""amount": "1d10 +""#, "entries[2].grants[1].healing.amount"),
        (#""10": "4""#, #""21": "4""#, "entries[2].scaling[0].values.21"),
        (#""id": "heal""#, #""id": "second-wind""#, "entries[2].grants[1].id"),
        (#""tag": "fighting-style""#, #""tag": "x""#, "entries[1].grants[0].from"),
        ("(srd:feat/defense)", "(https://example.com)", "entries[1].text"),
        (
            #""details": { "kind": "rule" },"#,
            #""details": { "kind": "rule" }, "grants": [{ "type": "entry", "entry": "srd:rule/sap" }],"#,
            "entries[6].grants",
        ),
    ])
    func reportsBrokenField(original: String, replacement: String, path: String) throws {
        let json = String(decoding: try fixture("srd-sample"), as: UTF8.self)
        let range = try #require(json.range(of: original))
        let broken = json.replacingCharacters(in: range, with: replacement)
        let error = #expect(throws: ContentError.self) {
            try PackReader.read(data: Data(broken.utf8))
        }
        #expect(error?.issues.first?.path == path, "\(String(describing: error))")
    }

    @Test
    func rejectsIDsFromOtherPacks() throws {
        let data = try fixture("srd-sample")
        let srd = try PackReader.read(data: data)
        let error = #expect(throws: ContentError.self) {
            try PackReader.read(data: data, otherEntries: entries(srd))
        }
        #expect(error?.issues.count == srd.entries.count)
    }

    @Test
    func parsesFormulas() throws {
        func parse(_ string: String) throws -> Formula.Expression {
            try Formula(string: string).expression
        }
        #expect(try parse("3") == .constant(3))
        #expect(try parse("2d6-1") == .sum([.dice(count: 2, sides: 6), .negative(.constant(1))]))
        #expect(try parse("5 * classLevel") == .product(5, .variable(.classLevel)))
        #expect(try parse("max(1, mod(cha))") == .maximum([.constant(1), .abilityModifier(.cha)]))
        let reference = try PartReference(string: "srd:class/monk#die")
        #expect(try parse("scale(srd:class/monk#die)") == .scaling(reference))
        #expect(reference.entry?.string == "srd:class/monk" && reference.part.string == "die")
        for invalid in ["", "1 +", "1 2", "0d6", "1d", "mod(x)", "max(1", "foo", "prof * 2", "1.5"] {
            #expect(throws: ParseError.self) { try Formula(string: invalid) }
        }
    }
}
