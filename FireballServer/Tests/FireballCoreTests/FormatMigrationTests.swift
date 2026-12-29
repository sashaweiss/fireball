import Foundation
import Testing
@testable import FireballCore

/// Files in older and newer formats: at launch, while the server runs, and when
/// imported.
struct FormatMigrationTests {
    private let directory: TemporaryDirectory
    private let migration: Migration
    private let router: Router
    private let tides = "packs/homebrew/tides.json"
    private let fighterID = "7e0d1d0a-3c0b-4e0e-9c55-0b0f6b1b7a01"

    private var fighterPath: String { "characters/Brunna-\(fighterID).json" }

    init() throws {
        directory = try TemporaryDirectory()
        migration = Migration(directory: directory.url)
        router = Router(version: "9.9.9", directory: directory.url)
        // Or everything in `packs/` would be old homebrew.
        try migration.run()
    }

    /// `grant` goes in the pack's only entry, a feat.
    private func pack(
        id: String = "tides",
        name: String = "Tides",
        version: Int = 1,
        grant: String = #"{"type": "hitDamage", "amount": "2", "range": "melee"}"#,
    ) -> Data {
        Data("""
        {"schemaVersion": \(version), "id": "\(id)", "name": "\(name)", "entries": [{
          "id": "\(id):feat/surge", "name": "Surge", "text": "Big.",
          "details": {"kind": "feat"}, "grants": [\(grant)]}]}
        """.utf8)
    }

    private let plainGrant = #"{"type": "resistance", "damageType": "fire"}"#

    private func settings(version: Int = 1) -> Data {
        Data(#"{"schemaVersion": \#(version), "disabledPacks": ["reefs"]}"#.utf8)
    }

    private func fighter(version: Int = 1) throws -> Data {
        var file = try JSONDecoder().decode(JSONValue.self, from: exampleFighterData())
        file["schemaVersion"] = .integer(version)
        if version < 4 {
            file["coins"] = nil
            file["copper"] = .integer(12_345)
        }
        if version == 1 {
            file["grants"] = try JSONDecoder().decode(JSONValue.self, from: Data("""
            [{"type": "hitDamage", "amount": "2", "includesUnarmed": true}]
            """.utf8))
        }
        return try StrictJSON.write(file)
    }

    private func read(_ path: String) -> Data? {
        try? Data(contentsOf: directory.url.appendingPathComponent(path))
    }

    private func version(_ path: String) throws -> JSONValue? {
        let data = try #require(read(path))
        return try JSONDecoder().decode(JSONValue.self, from: data)["schemaVersion"]
    }

    private var current: JSONValue { .integer(Schema.currentVersion) }

    private func files() throws -> [String: Data] {
        let paths = try FileManager.default.subpathsOfDirectory(atPath: directory.url.path)
        return Dictionary(uniqueKeysWithValues: paths.compactMap { path in
            read(path).map { (path.replacingOccurrences(of: "\\", with: "/"), $0) }
        })
    }

    private func send(
        _ method: String,
        _ uri: String,
        _ body: Data = Data("{}".utf8),
    ) async throws -> (status: Int, body: JSONValue) {
        let response = await router.handle(Request(
            method: method,
            uri: "/api/\(uri)",
            headers: ["host": "localhost"],
            body: body,
        ))
        return (response.status, try JSONDecoder().decode(JSONValue.self, from: response.body))
    }

    private func notice() async throws -> JSONValue? {
        try await send("GET", "notice").body["updatedPacks"]
    }

    private func newer(_ name: String) -> String {
        "\(name) was made with a newer version of Fireball. Update Fireball to use it."
    }

    // MARK: - At launch

    @Test
    func updatesEveryKindOfFile() async throws {
        let old = [
            tides: pack(),
            "packs/reefs.json": pack(id: "reefs", name: "Reefs", grant: plainGrant),
            fighterPath: try fighter(),
            "settings.json": settings(),
        ]
        for (path, data) in old { try directory.write(data, path: path) }
        #expect(migration.isNeeded)
        try migration.run()

        for (path, data) in old {
            #expect(try version(path) == current)
            #expect(read("backups/\(path)") == data)
        }
        // Reefs only got a new version number.
        #expect(try await notice() == .array([.string("Tides")]))
        let packs = await ContentStore(directory: directory.url).packs()
        #expect(packs.problems.isEmpty)
        #expect(packs.packs.map { $0.isEnabled } == [true, false, true])
        let characters = await CharacterStore(directory: directory.url).all()
        #expect(characters.characters.count == 1 && characters.problems.isEmpty)

        // Nothing is left to do.
        #expect(!migration.isNeeded)
        let after = try files()
        try migration.run()
        #expect(try files() == after)
    }

    @Test(arguments: [
        (12_345, [123, 4, 5]),
        (0, [0, 0, 0]),
        (9, [0, 0, 9]),
        (70, [0, 7, 0]),
        (1_000_000_000, [10_000_000, 0, 0]),
    ])
    func separatesCoins(copper: Int, expected: [Int]) throws {
        var file = try JSONDecoder().decode(JSONValue.self, from: fighter(version: 3))
        file["copper"] = .integer(copper)
        let coins = try PlayerCharacter.read(data: StrictJSON.write(file)).coins
        #expect([coins.gold, coins.silver, coins.copper] == expected)
        #expect(coins.platinum == 0 && coins.electrum == 0)
    }

    @Test(arguments: [#""1""#, "-1", "1.5", "null"])
    func rejectsBrokenMoney(copper: String) throws {
        var file = try JSONDecoder().decode(JSONValue.self, from: fighter(version: 3))
        file["copper"] = try JSONDecoder().decode(JSONValue.self, from: Data(copper.utf8))
        let data = try StrictJSON.write(file)
        #expect(throws: ContentError.self) { try PlayerCharacter.read(data: data) }
    }

    /// Through 0.5.2, homebrew was somewhere else too.
    @Test
    func updatesPacksThatMove() async throws {
        let directory = try TemporaryDirectory()
        try directory.write(pack(), path: "packs/tides.json")
        try directory.write(pack(id: "reefs", name: "Reefs"), path: "books/reefs.json")
        try Migration(directory: directory.url).run()
        let packs = await ContentStore(directory: directory.url).packs()
        #expect(packs.packs.map { $0.kind } == [.srd, .book, .homebrew])
        #expect(!Migration(directory: directory.url).isNeeded)
        #expect(Set(UpdateNotice(directory: directory.url).packs) == ["Tides", "Reefs"])
    }

    @Test
    func leavesCurrentFilesAlone() async throws {
        // Not how Fireball writes files, so a rewrite would show.
        let data = pack(version: Schema.currentVersion, grant: plainGrant)
        try directory.write(data, path: tides)
        try directory.write(settings(version: Schema.currentVersion), path: "settings.json")
        #expect(!migration.isNeeded)
        let before = try files()
        try migration.run()
        #expect(try files() == before)
        #expect(try await notice() == .array([]))
    }

    @Test
    func finishesWhatWasInterrupted() async throws {
        try directory.write(pack(), path: tides)
        try directory.write(pack(id: "reefs", name: "Reefs"), path: "packs/reefs.json")
        // Stopped between keeping a copy of Tides and writing it.
        try directory.write(pack(), path: "backups/\(tides)")
        try UpdateNotice(directory: directory.url).add(pack: "Tides")
        #expect(migration.isNeeded)
        try migration.run()
        #expect(try version(tides) == current && version("packs/reefs.json") == current)
        #expect(read("backups/packs/homebrew/tides-2.json") == nil)
        #expect(try await notice() == .array([.string("Tides"), .string("Reefs")]))
    }

    @Test
    func neverReplacesACopy() throws {
        for path in ["backups/\(tides)", "backups/packs/homebrew/tides-2.json"] {
            try directory.write(Data("from \(path)".utf8), path: path)
        }
        try directory.write(pack(), path: tides)
        try migration.run()
        #expect(read("backups/\(tides)") == Data("from backups/\(tides)".utf8))
        #expect(read("backups/packs/homebrew/tides-3.json") == pack())
    }

    @Test
    func leavesFilesItCannotUpdate() async throws {
        let broken = pack(grant: #"{"type": "hitDamage", "amount": "2", "range": "reach"}"#)
        try directory.write(broken, path: "packs/homebrew/broken.json")
        try directory.write(Data("{".utf8), path: "packs/homebrew/cut.json")
        let typo = pack(id: "typo", grant: #"{"type": "hitDamage", "amuont": "2"}"#)
        try directory.write(typo, path: "packs/homebrew/typo.json")
        try directory.write(pack(id: "reefs", name: "Reefs"), path: "packs/reefs.json")
        for _ in 1...2 { try migration.run() }
        let packs = await ContentStore(directory: directory.url).packs()
        #expect(read("packs/homebrew/broken.json") == broken)
        #expect(read("packs/homebrew/typo.json") == typo)
        #expect(packs.problems[0].issues.map { $0.description } == [
            "entries[0].grants[0].range: must be melee or ranged",
        ])
        #expect(read("packs/homebrew/cut.json") == Data("{".utf8))
        #expect(read("backups/packs/homebrew/broken.json") == nil)
        #expect(try version("packs/reefs.json") == current)
        #expect(try await notice() == .array([.string("Reefs")]))
        #expect(packs.packs.map { $0.name }.contains("Reefs"))
        #expect(packs.problems.map { $0.source } == ["broken.json", "cut.json", "typo.json"])
    }

    @Test
    func noticeLastsUntilItIsDismissed() async throws {
        try directory.write(pack(), path: tides)
        try migration.run()
        try migration.run()
        for _ in 1...2 { #expect(try await notice() == .array([.string("Tides")])) }
        // Reefs was updated after the page showed the dialog.
        try directory.write(pack(id: "reefs", name: "Reefs"), path: "packs/reefs.json")
        try migration.run()
        for name in ["Tides", "Tides", "Reefs"] {
            #expect(try await notice() != .array([]))
            let shown = Data(#"{"updatedPacks": ["\#(name)"]}"#.utf8)
            #expect(try await send("POST", "notice/dismiss", shown).status == 200)
        }
        try migration.run()
        #expect(try await notice() == .array([]))
    }

    /// The bundled one is used instead.
    @Test
    func noticeLeavesOutTheSRD() async throws {
        try directory.write(pack(id: "srd", name: "SRD"), path: "packs/srd.json")
        try migration.run()
        #expect(try await notice() == .array([]))
    }

    private func date(_ path: String, _ date: Date) throws {
        try FileManager.default.setAttributes(
            [.modificationDate: date],
            ofItemAtPath: directory.url.appendingPathComponent(path).path,
        )
    }

    /// The last saved copy is the one that's used.
    @Test(arguments: [1, Schema.currentVersion])
    func keepsTheLatestCopyOfACharacter(version: Int) async throws {
        var latest = try JSONDecoder().decode(JSONValue.self, from: fighter(version: version))
        latest["damageTaken"] = .integer(7)
        let copy = "characters/Copy of Brunna-\(fighterID).json"
        try directory.write(StrictJSON.write(latest), path: fighterPath)
        try directory.write(fighter(), path: copy)
        try date(fighterPath, Date(timeIntervalSinceNow: -100))
        try date(copy, Date(timeIntervalSinceNow: -100_000))
        try migration.run()
        #expect(!migration.isNeeded)
        let id = try #require(UUID(uuidString: fighterID))
        let store = CharacterStore(directory: directory.url)
        #expect(try await store.character(id: id).damageTaken == 7)
    }

    @Test
    func newerCharacterIsNotReplacedByAnOlderCopy() async throws {
        let copy = "characters/Copy of Brunna-\(fighterID).json"
        try directory.write(fighter(version: next), path: fighterPath)
        try directory.write(fighter(version: Schema.currentVersion), path: copy)
        try date(copy, Date(timeIntervalSinceNow: -100_000))
        let characters = await CharacterStore(directory: directory.url).all()
        #expect(characters.characters.isEmpty && characters.problems.count == 1)
    }

#if !os(Windows)
    private func setMode(_ mode: Int, path: String) throws {
        try FileManager.default.setAttributes(
            [.posixPermissions: mode],
            ofItemAtPath: directory.url.appendingPathComponent(path).path,
        )
    }

    /// Unless this is run as root.
    @Test(.enabled(if: getuid() != 0))
    func usesFilesItCannotWrite() async throws {
        try directory.write(pack(), path: tides)
        try setMode(0o555, path: "packs/homebrew")
        defer { try? setMode(0o755, path: "packs/homebrew") }
        for _ in 1...2 { try migration.run() }
        #expect(read(tides) == pack())
        #expect(read("backups/packs/homebrew/tides-2.json") == nil)
        #expect(try await notice() == .array([]))
        let packs = await ContentStore(directory: directory.url).packs()
        #expect(packs.packs.map { $0.name }.contains("Tides") && packs.problems.isEmpty)

        try setMode(0o755, path: "packs/homebrew")
        try migration.run()
        #expect(try version(tides) == current)
        #expect(try await notice() == .array([.string("Tides")]))
    }

    private func isLink(_ path: String) -> Bool {
        let path = directory.url.appendingPathComponent(path).path
        return (try? FileManager.default.destinationOfSymbolicLink(atPath: path)) != nil
    }

    private func link(_ path: String, to destination: String) throws {
        try FileManager.default.createSymbolicLink(
            at: directory.url.appendingPathComponent(path),
            withDestinationURL: directory.url.appendingPathComponent(destination),
        )
    }

    @Test
    func writesThroughLinks() async throws {
        try directory.write(pack(), path: "elsewhere/tides.json")
        try directory.write(try fighter(), path: "people/Brunna-\(fighterID).json")
        try link(tides, to: "elsewhere/tides.json")
        try link("characters", to: "people")
        try migration.run()
        #expect(isLink(tides) && isLink("characters"))
        #expect(try version("elsewhere/tides.json") == current)
        #expect(try version("people/Brunna-\(fighterID).json") == current)
        #expect(read("backups/\(tides)") == pack())

        // The config directory itself can be one.
        let home = try TemporaryDirectory()
        let linked = home.url.appendingPathComponent("fireball")
        try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: directory.url)
        try directory.write(pack(id: "reefs", name: "Reefs"), path: "packs/reefs.json")
        try Migration(directory: linked).run()
        #expect(try version("packs/reefs.json") == current)
        #expect(read("backups/packs/reefs.json") == pack(id: "reefs", name: "Reefs"))
    }

    @Test
    func savesCharactersThroughLinks() async throws {
        try directory.write(try fighter(), path: "elsewhere/brunna.json")
        try directory.write(Data(), path: "characters/notes.txt")
        try link(fighterPath, to: "elsewhere/brunna.json")
        let id = try #require(UUID(uuidString: fighterID))
        _ = try await CharacterStore(directory: directory.url).update(id: id) { $0.damageTaken = 1 }
        #expect(try version("elsewhere/brunna.json") == current)
        let names = try FileManager.default.contentsOfDirectory(
            atPath: directory.url.appendingPathComponent("characters").path,
        )
        #expect(names.filter { isLink("characters/\($0)") }.count == 1)
    }
#endif

    // MARK: - While it runs

    @Test
    func usesOldFilesAddedLater() async throws {
        #expect(try await send("GET", "packs").status == 200)
        try directory.write(pack(), path: tides)
        try directory.write(settings(), path: "settings.json")
        try directory.write(try fighter(), path: fighterPath)
        let list = try await send("GET", "packs").body
        #expect(list["problems"] == .array([]))
        #expect(try await send("GET", "characters/\(fighterID)").status == 200)
        // Only reading them.
        #expect(read(tides) == pack())

        // Changing them does.
        let profile = Data(#"{"name": "Tides 2", "version": "1.2"}"#.utf8)
        #expect(try await send("POST", "packs/tides", profile).status == 200)
        let enabled = Data(#"{"packs": ["tides"], "isEnabled": false}"#.utf8)
        #expect(try await send("POST", "packs/enabled", enabled).status == 200)
        let id = try #require(UUID(uuidString: fighterID))
        _ = try await CharacterStore(directory: directory.url).update(id: id) { $0.damageTaken = 1 }
        #expect(try version(tides) == current && version("settings.json") == current)
        #expect(read("backups/\(tides)") == pack())
        #expect(read("backups/settings.json") == settings())
        #expect(read("backups/\(fighterPath)") == (try fighter()))
        #expect(!migration.isNeeded)
    }

    @Test
    func importsOldExports() async throws {
        #expect(try await send("POST", "packs/check", pack()).body["name"] == .string("Tides"))
        #expect(try await send("POST", "packs/import/book", pack()).status == 201)
        #expect(try version("packs/tides.json") == current)
        #expect(try await send("POST", "packs/replace", pack()).status == 200)
        let entry = try await send("GET", "entries/tides:feat/surge").body["entry"]
        #expect(entry?["grants"] == .array([.object([
            "type": .string("hitDamage"),
            "amount": .string("2"),
            "attacks": .array([.string("melee")]),
        ])]))
        let character = try await send("POST", "characters/import", fighter())
        #expect(character.body["isAdded"] == .bool(true))
        #expect(!migration.isNeeded)
        // The player just did this, so there's nothing to tell them.
        #expect(try await notice() == .array([]))
    }

    // MARK: - Newer versions

    private let next = Schema.currentVersion + 1

    @Test
    func leavesNewerFilesAlone() async throws {
        let newerFiles = [
            tides: pack(version: next),
            fighterPath: try fighter(version: next),
            "settings.json": settings(version: next),
        ]
        for (path, data) in newerFiles { try directory.write(data, path: path) }
        try directory.write(pack(id: "reefs", name: "Reefs"), path: "packs/reefs.json")
        try await CharacterStore(directory: directory.url).add(PlayerCharacter(name: "Ada"))
        try migration.run()

        let list = await ContentStore(directory: directory.url).packs()
        #expect(list.packs.map { $0.name }.contains("Reefs"))
        #expect(list.problems.map { $0.issues.map { $0.description } }
            == [[newer("Tides")], [newer("This file")]])

        let characters = await CharacterStore(directory: directory.url).all()
        #expect(characters.characters.map { $0.name } == ["Ada"])
        #expect(characters.problems.map { $0.issues.map { $0.description } }
            == [[newer("Brunna Ironvow")]])

        // Nothing the player does changes them.
        let enabled = Data(#"{"packs": ["reefs"], "isEnabled": false}"#.utf8)
        let current = try exampleFighterData()
        for (method, uri, body, name) in [
            ("GET", "characters/\(fighterID)", Data(), "Brunna Ironvow"),
            ("GET", "characters/\(fighterID)/file", Data(), "Brunna Ironvow"),
            ("DELETE", "characters/\(fighterID)", Data(), "Brunna Ironvow"),
            ("POST", "characters/import", current, "Brunna Ironvow"),
            ("POST", "characters/replace", current, "Brunna Ironvow"),
            ("POST", "characters/\(fighterID)/profile", Data(#"{"name": "x"}"#.utf8), "Brunna Ironvow"),
            ("POST", "packs/enabled", enabled, "Your settings file"),
        ] {
            let response = try await send(method, uri, body)
            #expect(response.status == 400, "\(method) \(uri)")
            #expect(response.body["error"] == .string(newer(name)), "\(method) \(uri)")
        }
        #expect(try await send("POST", "packs", Data(#"{"name": "Tides"}"#.utf8)).status == 201)
        for (path, data) in newerFiles { #expect(read(path) == data) }
        #expect(read("backups/\(tides)") == nil)
    }

    @Test
    func neverSavesOverNewerHomebrew() async throws {
        let data = pack(name: "Homebrew", version: next)
        try directory.write(data, path: "packs/homebrew/homebrew.json")
        let entry = """
        {"entries": [{"id": "\(UUID())", "name": "X", "text": "", "details": {"kind": "feat"}}]}
        """
        let saved = try await send("POST", "entries", Data(entry.utf8))
        #expect(saved.status == 400 && saved.body["error"] == .string(newer("Homebrew")))
        #expect(read("packs/homebrew/homebrew.json") == data)
    }

    @Test
    func refusesToImportNewerFiles() async throws {
        for uri in ["packs/check", "packs/import/book", "packs/replace"] {
            let response = try await send("POST", uri, pack(version: next))
            #expect(response.status == 400 && response.body["error"] == .string(newer("Tides")))
        }
        for uri in ["characters/import", "characters/copy"] {
            let response = try await send("POST", uri, fighter(version: next))
            #expect(response.status == 400)
            #expect(response.body["error"] == .string(newer("Brunna Ironvow")))
        }
        #expect(!migration.isNeeded)
    }

    // MARK: - Pack versions

    @Test
    func keepsPackVersions() async throws {
        #expect(try await send("POST", "packs/import/homebrew", pack()).status == 201)
        func version() async throws -> JSONValue? {
            try await send("GET", "packs/tides/file").body["version"]
        }
        #expect(try await version() == nil)
        let profile = Data(#"{"name": "Tides", "version": " 1.2 "}"#.utf8)
        #expect(try await send("POST", "packs/tides", profile).status == 200)
        #expect(try await version() == .string("1.2"))

        let copy = try await send("POST", "packs/tides/copy").body
        guard case .string(let id)? = copy["id"] else {
            Issue.record("no copy")
            return
        }
        #expect(try await send("GET", "packs/\(id)/file").body["version"] == .string("1.2"))

        let check = try await send("POST", "packs/check", pack()).body
        #expect(check["version"] == nil && check["existing"]?["version"] == .string("1.2"))
        let versions = await ContentStore(directory: directory.url).packs().packs
            .map { $0.version }
        #expect(versions == [nil, "1.2", "1.2"])
        let cleared = Data(#"{"name": "Tides", "version": " "}"#.utf8)
        #expect(try await send("POST", "packs/tides", cleared).status == 200)
        #expect(try await version() == nil)
    }
}
