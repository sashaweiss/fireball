import Foundation
import Testing
@testable import FireballCore

/// Content and files that are broken, extreme, or made to cause trouble.
struct RobustnessTests {
    private let srd = ContentStore.srd

    private func entry(
        _ id: String,
        details: String = #"{"kind": "feature"}"#,
        text: String = "",
        rest: String = "",
    ) throws -> Entry {
        let json = """
        {"id": "\(id)", "name": "\(id)", "text": "\(text)", "details": \(details),
         "isFullyAutomated": true\(rest.isEmpty ? "" : ", \(rest)")}
        """
        return try StrictJSON.decode(Entry.self, data: Data(json.utf8))
    }

    private func pack(_ name: String, id: String? = nil, _ entries: Entry...) -> Pack {
        pack(name, id: id, entries)
    }

    private func pack(_ name: String, id: String? = nil, _ entries: [Entry]) -> Pack {
        Pack(schemaVersion: 1, id: id ?? name, name: name, entries: entries)
    }

    private func issues(_ entry: Entry) -> [String] {
        ContentValidator.issues(pack: pack("Test", entry), otherEntries: [:]).map { $0.message }
    }

    private func speedModifier(_ amount: String, rest: String = "") -> String {
        """
        "grants": [{"type": "modifier", "stat": "speed.walk", "operation": "add",
                    "amount": "\(amount)"}]\(rest)
        """
    }

    // MARK: - Limits

    @Test
    func largeNumbersDontOverflow() throws {
        #expect(throws: ParseError.self) { try Formula(string: "9223372036854775807") }
        #expect(throws: ParseError.self) { try Formula(string: "2000d6") }
        // Allowed on their own, but their products are huge.
        let nested = "1000000 * max(1000000 * max(1000000 * max(1000000)))"
        var fighter = try exampleFighter()
        let json = #"{"type": "modifier", "stat": "STAT", "operation": "add", "amount": "\#(nested)"}"#
        fighter.grants = try ["speed.walk", "abilityScore.con", "armorClass", "weaponDamage.melee"].map {
            let json = json.replacingOccurrences(of: "STAT", with: $0)
            return try StrictJSON.decode(LeveledGrant.self, data: Data(json.utf8))
        }
        let sheet = Sheet.derive(character: fighter, content: Content(srd: srd))
        #expect(sheet.speed.total > 1_000_000)
        #expect(throws: Never.self) { try JSONEncoder().encode(sheet) }
    }

    @Test(arguments: [
        (#""hitDie": 10"#, #""hitDie": 9223372036854775807"#),
        (#""weight": 3"#, #""weight": 1e308"#),
        (#""weight": 3"#, #""weight": -1"#),
    ])
    func rejectsNumbersOutOfRange(original: String, replacement: String) throws {
        let json = String(decoding: try fixture("srd-sample"), as: UTF8.self)
        let range = try #require(json.range(of: original))
        let broken = json.replacingCharacters(in: range, with: replacement)
        #expect(throws: ContentError.self) { try Pack.read(data: Data(broken.utf8)) }
    }

    @Test
    func rejectsDeepNesting() throws {
        let deep = String(repeating: "max(", count: 5000) + "1" + String(repeating: ")", count: 5000)
        #expect(throws: ParseError.self) { try Formula(string: deep) }

        var grants = "[]"
        for index in 0..<100 {
            grants = """
            [{"type": "choice", "id": "c\(index)", "name": "c", "count": "1", "from":
              {"type": "options", "options": [{"id": "o\(index)", "name": "o", "grants": \(grants)}]}}]
            """
        }
        #expect(throws: ContentError.self) { try entry("deep", rest: #""grants": \#(grants)"#) }
    }

    @Test
    func stopsLongChains() throws {
        let entries = try (0..<2000).map {
            try entry("e\($0)", rest: #""grants": [{"type": "entry", "entry": "e\#($0 + 1)"}]"#)
        } + [try entry("e2000")]
        let content = Content(srd: srd, homebrew: [pack("Chain", entries)])
        #expect(content.problems.isEmpty)
        var fighter = try exampleFighter()
        fighter.species = EntryID(trusted: "e0")
        let sheet = Sheet.derive(character: fighter, content: content)
        #expect(sheet.warnings.contains { $0.contains("too long a chain") })
    }

    @Test
    func checksLinksQuickly() throws {
        let entry = try entry("links", text: String(repeating: "](", count: 100_000))
        let start = Date()
        #expect(issues(entry).isEmpty)
        #expect(Date().timeIntervalSince(start) < 5)
    }

    // MARK: - Formulas

    @Test
    func rejectsFormulasThatWouldBeIgnored() throws {
        let scaling = { (value: String) in
            #", "scaling": [{"id": "s", "name": "s", "values": {"1": "\#(value)"}}]"#
        }
        #expect(issues(try entry("a", rest: speedModifier("5 + prof"))).isEmpty)
        for (amount, value) in [
            ("1d4", "1"),
            ("spellDC", "1"),
            ("scale(s)", "1d8"),
            ("max(1, scale(s))", "1d8"),
            ("1", "mod(str)"),
            ("1", "scale(s)"),
            ("1", "max(1d6, 2)"),
            ("1", "spellMod"),
        ] {
            let entry = try entry("a", rest: speedModifier(amount, rest: scaling(value)))
            #expect(!issues(entry).isEmpty, "\(amount), \(value)")
        }
    }

    @Test
    func rejectsRepeatedCosts() throws {
        let cost = #"{"resource": "r", "amount": "1"}"#
        let entry = try entry("a", rest: """
        "grants": [{"type": "resource", "id": "r", "name": "r", "maximum": "1", "recovery": []},
          {"type": "action", "id": "a", "name": "a", "activation": "action", "costs": [\(cost), \(cost)]}]
        """)
        #expect(issues(entry) == ["listed twice"])
    }

    // MARK: - Packs and edits

    @Test
    func reservesIDs() throws {
        #expect(issues(try entry("srd:new")) == ["'srd:new' is reserved"])
        #expect(issues(try entry("character")) == ["'character' is reserved"])
    }

    @Test
    func brokenPacksDontAffectOthers() throws {
        let broken = pack("Old", id: "same", try entry("x", rest: speedModifier("1d4")))
        let fixed = pack("New", id: "same", try entry("x"))
        let content = Content(srd: srd, homebrew: [broken, fixed])
        #expect(content.packs.map { $0.name } == [srd.name, "New"])
        #expect(content.problems.map { $0.source } == ["Old"])

        // The first of two valid packs wins, whatever they're called.
        let clash = Content(srd: srd, homebrew: [
            pack("Z", try entry("x", text: "mine")),
            pack("A", try entry("x", text: "theirs")),
        ])
        #expect(clash.entries[EntryID(trusted: "x")]?.text == "mine")
        #expect(clash.problems.first?.issues.first?.message == "'x' is already used by 'Z'")
    }

    @Test
    func editsAreCheckedTogether() throws {
        func original(_ id: String) throws -> Entry {
            try #require(srd.entries.first { $0.id.string == id })
        }
        let wind = try original("srd:feature/second-wind")
        let defense = try original("srd:feat/defense")
        var needsNewScaling = defense
        needsNewScaling.grants = try [StrictJSON.decode(LeveledGrant.self, data: Data("""
        {"type": "modifier", "stat": "armorClass", "operation": "add",
         "amount": "scale(srd:feature/second-wind#extra)"}
        """.utf8))]
        var addsScaling = wind
        addsScaling.scaling.append(try StrictJSON.decode(Scaling.self, data: Data("""
        {"id": "extra", "name": "Extra", "values": {"1": "1"}}
        """.utf8)))
        let edits = [
            ContentEdit(original: defense, entry: needsNewScaling),
            ContentEdit(original: wind, entry: addsScaling),
        ]
        #expect(Content(srd: srd, edits: edits).edits.count == 2)
        #expect(Content(srd: srd, edits: edits.reversed()).edits.count == 2)
        #expect(Content(srd: srd, edits: [edits[0]]).edits.isEmpty)

        // One that breaks an entry nobody edited is dropped, and only that one.
        let homebrew = pack("Test", try entry("x", rest: speedModifier(
            "scale(srd:feature/second-wind#\(wind.scaling[0].id.string))",
        )))
        var removesScaling = wind
        removesScaling.scaling = []
        removesScaling.grants = []
        var renamed = defense
        renamed.name = "Defence"
        let content = Content(srd: srd, homebrew: [homebrew], edits: [
            ContentEdit(original: wind, entry: removesScaling),
            ContentEdit(original: defense, entry: renamed),
        ])
        #expect(content.edits.keys.map { $0.string } == ["srd:feat/defense"])
        #expect(content.problems.map { $0.source } == ["Edit to Second Wind"])

        let moved = ContentEdit(original: defense, entry: wind)
        #expect(Content(srd: srd, edits: [moved]).edits.isEmpty)
    }

    @Test
    func noticesChangesBehindLinks() async throws {
        let directory = try TemporaryDirectory()
        let store = ContentStore(directory: directory.url)
        try directory.write(StrictJSON.write(pack("One", try entry("x"))), path: "real.json")
        try directory.write(Data(), path: "packs/empty.txt")
        try FileManager.default.createSymbolicLink(
            at: directory.url.appendingPathComponent("packs/link.json"),
            withDestinationURL: directory.url.appendingPathComponent("real.json"),
        )
        #expect(await store.content().packs.last?.name == "One")
        try directory.write(StrictJSON.write(pack("Another", try entry("x"))), path: "real.json")
        #expect(await store.content().packs.last?.name == "Another")
    }

    // MARK: - Characters

    @Test
    func copiedCharacterFilesDontOverwriteTheOriginal() async throws {
        let directory = try TemporaryDirectory()
        let store = CharacterStore(directory: directory.url)
        let fighter = try exampleFighter()
        try await store.add(fighter)
        let copy = UUID()
        try directory.write(
            StrictJSON.write(fighter),
            path: "characters/\(copy.uuidString.lowercased()).json",
        )
        await #expect(throws: ParseError.self) {
            try await store.update(id: copy) { $0.damageTaken = 5 }
        }
        #expect(await store.all() == [fighter])
    }

    @Test
    func readsLowercaseIDs() throws {
        let fighter = try exampleFighter()
        let id = fighter.id.uuidString
        let json = String(decoding: try exampleFighterData(), as: UTF8.self)
            .replacingOccurrences(of: id, with: id.lowercased())
        #expect(try PlayerCharacter.read(data: Data(json.utf8)) == fighter)
    }

    @Test
    func rejectsCharactersOutOfRange() throws {
        let json = String(decoding: try exampleFighterData(), as: UTF8.self)
        for (original, replacement) in [
            (#""str" : "#, #""str" : -9223372036854775"#),
            (#""level" : 1"#, #""level" : 21"#),
            (#""copper" : "#, #""copper" : -1"#),
        ] {
            let range = try #require(json.range(of: original))
            let broken = json.replacingCharacters(in: range, with: replacement)
            #expect(throws: ContentError.self, "\(replacement)") {
                try PlayerCharacter.read(data: Data(broken.utf8))
            }
        }
    }
}
