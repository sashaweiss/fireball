import Foundation
import Testing
@testable import FireballCore

/// Creating and editing content, through the router.
struct ContentAPITests {
    private let directory: TemporaryDirectory
    private let router: Router

    init() throws {
        directory = try TemporaryDirectory()
        router = Router(version: "9.9.9", directory: directory.url)
    }

    private func send(
        _ method: String,
        _ uri: String,
        _ body: [String: Any] = [:],
    ) async throws -> (status: Int, body: [String: Any]) {
        let response = await router.handle(Request(
            method: method,
            uri: "/api/\(uri)",
            headers: ["host": "localhost"],
            body: try JSONSerialization.data(withJSONObject: body),
        ))
        let json = try JSONSerialization.jsonObject(with: response.body)
        return (response.status, try #require(json as? [String: Any]))
    }

    private func feature(id: String = UUID().uuidString, grants: [[String: Any]]) -> [String: Any] {
        [
            "id": id,
            "name": "Test",
            "text": "",
            "isFullyAutomated": true,
            "details": ["kind": "feature"],
            "grants": grants,
        ]
    }

    private func entry(_ id: String) async throws -> [String: Any] {
        try #require(try await send("GET", "entries/\(id)").body["entry"] as? [String: Any])
    }

    private func save(
        _ entries: [String: Any]...,
        pack: String? = nil,
    ) async throws -> (status: Int, body: [String: Any]) {
        var body: [String: Any] = ["entries": entries]
        body["pack"] = pack
        return try await send("POST", "entries", body)
    }

    private func names(_ directory: String) -> [String] {
        let url = self.directory.url.appendingPathComponent(directory)
        return (try? FileManager.default.contentsOfDirectory(atPath: url.path))?.sorted() ?? []
    }

    @Test
    func createsChangesAndDeletesHomebrew() async throws {
        let id = UUID().uuidString
        var new = feature(id: id, grants: [["type": "resistance", "damageType": "fire"]])
        #expect(try await save(new).status == 200)
        new["name"] = "Renamed"
        let changed = try await save(new)
        #expect(changed.status == 200 && changed.body["isHomebrew"] as? Bool == true)
        #expect(try await entry(id)["name"] as? String == "Renamed")
        // A second one goes in the same pack.
        let user = feature(grants: [["type": "entry", "entry": id]])
        #expect(try await save(user).status == 200)
        #expect(names("packs") == ["homebrew.json"])

        let refused = try await send("DELETE", "entries/\(id)")
        #expect(refused.status == 400 && refused.body["error"] as? String == "Test still uses this")
        // Only that one gave it, so it goes too.
        #expect(try await send("DELETE", "entries/\(user["id"]!)").status == 200)
        #expect(try await send("GET", "entries/\(id)").status == 404)
    }

    @Test
    func keepsHomebrewInPacks() async throws {
        let first = try #require(try await send("POST", "packs", ["name": "Tides"]).body["id"] as? String)
        let second = try #require(try await send("POST", "packs", ["name": "Tides"]).body["id"] as? String)
        #expect(try await send("POST", "packs", ["name": " "]).status == 400)
        #expect(names("packs") == ["tides-2.json", "tides.json"])
        let id = UUID().uuidString
        let user = feature(grants: [["type": "entry", "entry": id]])
        // They refer to each other, so neither could be saved alone.
        #expect(try await save(user, pack: first).status == 400)
        #expect(try await save(user, feature(id: id, grants: []), pack: first).status == 200)
        #expect(try await save(feature(grants: []), pack: "nope").status == 400)

        #expect(try await save(feature(id: id, grants: []), pack: second).body["packID"] as? String == second)
        // Without a pack, it stays there.
        #expect(try await save(feature(id: id, grants: [])).body["packID"] as? String == second)
        #expect(try await send("DELETE", "packs/\(second)").status == 400)
        #expect(try await send("POST", "packs/\(first)", ["name": "Reefs", "author": "Ana"]).status == 200)

        let file = try await send("GET", "packs/\(first)/file").body
        #expect(file["name"] as? String == "Reefs" && file["author"] as? String == "Ana")
        #expect((file["entries"] as? [Any])?.count == 1)
        #expect(try await send("DELETE", "packs/\(first)").status == 200)
        #expect(names("removed") == ["tides.json"] && names("packs") == ["tides-2.json"])
        #expect(try await send("POST", "packs/import", file).body["isAdded"] as? Bool == true)
        #expect(names("packs") == ["reefs.json", "tides-2.json"])
        let again = try await send("POST", "packs/import", file).body
        #expect(again["isAdded"] as? Bool == false && again["existing"] as? String == "Reefs")
        #expect(try await send("POST", "packs/replace", file).body["isAdded"] as? Bool == true)
        #expect(names("packs").count == 2 && names("removed").count == 2)
    }

    @Test
    func turnsPacksOff() async throws {
        let first = try #require(try await send("POST", "packs", ["name": "Tides"]).body["id"] as? String)
        let second = try #require(try await send("POST", "packs", ["name": "Reefs"]).body["id"] as? String)
        let used = UUID().uuidString
        let user = UUID().uuidString
        #expect(try await save(feature(id: used, grants: []), pack: first).status == 200)
        let grants: [[String: Any]] = [["type": "entry", "entry": used]]
        #expect(try await save(feature(id: user, grants: grants), pack: second).status == 200)

        func turn(_ packs: [String], on isEnabled: Bool) async throws -> Int {
            let body: [String: Any] = ["packs": packs, "isEnabled": isEnabled]
            return try await send("POST", "packs/enabled", body).status
        }
        func inUse() async throws -> [Bool?] {
            let list = try await send("GET", "packs").body
            #expect((list["problems"] as? [Any])?.isEmpty == true)
            return try #require(list["packs"] as? [[String: Any]]).map { $0["isInUse"] as? Bool }
        }
        #expect(try await turn([first], on: false) == 200)
        // What uses it still works, and can be changed.
        #expect(try await inUse().count { $0 == true } == 2)
        #expect(try await send("GET", "entries/\(used)").status == 404)
        #expect(try await save(feature(id: user, grants: grants)).status == 200)
        #expect(try await save(feature(grants: []), pack: first).status == 400)

        #expect(try await turn([second, first], on: false) == 200)
        #expect(try await inUse() == [true, false, false])
        #expect(try await turn([first, second], on: true) == 200)
        #expect(try await inUse() == [true, true, true])
        #expect(try await send("GET", "entries/\(used)").status == 200)
        #expect(try await turn(["srd"], on: false) == 400)

        try directory.write(Data("{".utf8), path: "settings.json")
        #expect(try await turn([first], on: false) == 400)
    }

    @Test
    func turnsBooksOff() async throws {
        let used = "tides:feature/a"
        func book(name: String = "Book of Tides", grants: [[String: Any]] = []) -> [String: Any] {
            var weapon = feature(id: "tides:weapon/hook", grants: [])
            weapon["details"] = [
                "kind": "weapon",
                "category": "simple",
                "range": "melee",
                "damage": ["amount": "1d4", "type": "piercing"],
                "item": [String: Any](),
            ]
            return [
                "schemaVersion": 1,
                "id": "tides",
                "name": name,
                "entries": [feature(id: used, grants: grants), weapon],
            ]
        }
        func turn(on isEnabled: Bool) async throws {
            let body: [String: Any] = ["packs": ["tides"], "isEnabled": isEnabled]
            #expect(try await send("POST", "packs/enabled", body).status == 200)
        }
        func listed() async throws -> [String: Any] {
            let list = try await send("GET", "packs").body
            #expect((list["problems"] as? [Any])?.isEmpty == true)
            let packs = try #require(list["packs"] as? [[String: Any]])
            return try #require(packs.first { $0["id"] as? String == "tides" })
        }
        let imported = try await send("POST", "packs/import", book())
        #expect(imported.status == 200, "\(imported.body)")
        // The only item that the variant fits is in the book.
        let user = feature(grants: [["type": "entry", "entry": used]])
        var variant = feature(grants: [])
        variant["details"] = [
            "kind": "variant",
            "item": [String: Any](),
            "bases": ["kind": "weapon", "items": ["tides:weapon/hook"]],
            "magicBonus": 1,
        ]
        let saved = try await save(user, variant)
        #expect(saved.status == 200, "\(saved.body)")

        try await turn(on: false)
        let off = try await listed()
        #expect(off["isEnabled"] as? Bool == false && off["isInUse"] as? Bool == false)
        #expect(try await send("GET", "entries/\(used)").status == 404)
        #expect(try await send("GET", "entries/\(user["id"]!)").body["issues"] == nil)
        #expect(try await send("GET", "entries/\(variant["id"]!)").body["issues"] == nil)
        #expect(try await save(user, variant).status == 200)
        // Replacing it checks it, and leaves it off.
        let missing: [[String: Any]] = [["type": "entry", "entry": "tides:missing"]]
        #expect(try await send("POST", "packs/replace", book(grants: missing)).status == 400)
        #expect(try await send("POST", "packs/replace", book(name: "Tides 2")).status == 200)
        #expect(try await listed()["isEnabled"] as? Bool == false)

        try await turn(on: true)
        #expect(try await listed()["isInUse"] as? Bool == true)

        // Importing it again after removing it turns it on.
        try await turn(on: false)
        #expect(try await send("DELETE", "packs/tides").status == 200)
        #expect(try await send("POST", "packs/import", book()).status == 200)
        #expect(try await listed()["isInUse"] as? Bool == true)
    }

    @Test
    func importsBooks() async throws {
        let book: [String: Any] = [
            "schemaVersion": 1,
            "id": "tides",
            "name": "Book of Tides",
            "entries": [feature(id: "tides:feature/a", grants: [])],
        ]
        #expect(try await send("POST", "packs/import", book).status == 200)
        #expect(names("books") == ["tides.json"])
        var changed = feature(id: "tides:feature/a", grants: [])
        changed["name"] = "Changed"
        let refused = try await save(changed)
        #expect(refused.body["error"] as? String == "entries in books can't be changed; make a copy instead")
        #expect(try await entry("tides:feature/a")["name"] as? String == "Test")
        let packs = try #require(try await send("GET", "packs").body["packs"] as? [[String: Any]])
        #expect(packs.map { $0["kind"] as? String } == ["srd", "book"])

        var broken = book
        broken["id"] = "broken"
        broken["entries"] = [feature(id: "broken:x", grants: [["type": "entry", "entry": "broken:y"]])]
        #expect(try await send("POST", "packs/import", broken).status == 400)
        broken["id"] = "srd"
        #expect(try await send("POST", "packs/import", broken).status == 400)
        #expect(try await send("DELETE", "packs/srd").status == 400)
        #expect(names("books") == ["tides.json"])
    }

    @Test
    func reportsIssuesByField() async throws {
        let new = feature(grants: [
            ["type": "modifier", "stat": "armorClass", "operation": "add", "amount": "1d4"],
        ])
        let result = try await save(new)
        let issues = try #require(result.body["issues"] as? [[String: String]])
        #expect(result.status == 400)
        #expect(issues == [["path": "grants[0].amount", "message": "can't contain dice"]])
        #expect(names("packs").isEmpty)
        #expect(try await save(feature(id: "srd:x", grants: [])).status == 400)
    }

    @Test
    func leavesTheSRDAlone() async throws {
        let id = "srd:weapon/longsword"
        let original = try await entry(id)
        var changed = original
        changed["name"] = "Long Sword"
        #expect(try await save(changed).status == 400)
        #expect(try await send("DELETE", "entries/\(id)").status == 400)
        #expect(try await entry(id)["name"] as? String == "Longsword")

        // Edits from older versions are ignored.
        let edit: [String: Any] = ["schemaVersion": 1, "original": original, "entry": changed]
        try directory.write(JSONSerialization.data(withJSONObject: edit), path: "edits/a.json")
        #expect(try await entry(id)["name"] as? String == "Longsword")
        #expect((try await send("GET", "content").body["problems"] as? [Any])?.isEmpty == true)
    }

    @Test
    func deletesFeaturesWithWhatGivesThem() async throws {
        let ids = (0..<4).map { _ in UUID().uuidString }
        let pool: [String: Any] = [
            "type": "resource",
            "id": "pool",
            "name": "Pool",
            "maximum": "1",
            "recovery": [Any](),
        ]
        func gives(_ id: String) -> [String: Any] { ["type": "entry", "entry": id] }
        let use: [String: Any] = [
            "type": "action",
            "id": "use",
            "name": "Use",
            "activation": "action",
            "costs": [["resource": "\(ids[0])#pool", "amount": "1"]],
        ]
        var feat = feature(id: ids[0], grants: [pool, gives(ids[1]), gives(ids[3])])
        feat["details"] = ["kind": "feat"]
        let saved = try await save(
            feat,
            feature(id: ids[1], grants: [use, gives(ids[2])]),
            feature(id: ids[2], grants: []),
            feature(id: ids[3], grants: []),
            feature(grants: [gives(ids[3])]),
        )
        #expect(saved.status == 200, "\(saved.body)")
        #expect(try await send("DELETE", "entries/\(ids[1])").status == 400)
        #expect(try await send("DELETE", "entries/\(ids[0])").status == 200)
        // Something else gives the last one.
        for (id, status) in zip(ids, [404, 404, 404, 200]) {
            #expect(try await send("GET", "entries/\(id)").status == status)
        }
    }

    @Test
    func saysWhichEntryHasIssues() async throws {
        let bad: [String: Any] = [
            "type": "modifier",
            "stat": "armorClass",
            "operation": "add",
            "amount": "1d4",
        ]
        let result = try await save(feature(grants: []), feature(grants: [bad]))
        let issues = try #require(result.body["issues"] as? [[String: String]])
        #expect(issues.map { $0["path"] } == ["entries[1].grants[0].amount"])
    }

    @Test
    func deletesWhatHasCopies() async throws {
        let id = UUID().uuidString
        var copy = feature(grants: [])
        copy["copiedFrom"] = [id, "srd:feature/ki"]
        #expect(try await save(feature(id: id, grants: []), copy).status == 200)
        #expect(try await send("DELETE", "entries/\(id)").status == 200)
        let kept = try await entry(try #require(copy["id"] as? String))
        #expect(kept["copiedFrom"] as? [String] == [id, "srd:feature/ki"])
    }

    @Test
    func refusesToBreakOtherContent() async throws {
        let id = UUID().uuidString
        let pool: [String: Any] = [
            "type": "resource",
            "id": "pool",
            "name": "Pool",
            "maximum": "1",
            "recovery": [Any](),
        ]
        #expect(try await save(feature(id: id, grants: [pool])).status == 200)
        let user = feature(grants: [[
            "type": "action",
            "id": "use",
            "name": "Use",
            "activation": "action",
            "costs": [["resource": "\(id)#pool", "amount": "1"]],
        ]])
        #expect(try await save(user).status == 200)
        #expect(try await save(feature(id: id, grants: [])).status == 400)
        #expect(try await send("GET", "entries/\(user["id"]!)").status == 200)
    }

    @Test
    func neverReplacesUnreadableFiles() async throws {
        try directory.write(Data("{".utf8), path: "packs/homebrew.json")
        #expect(try await save(feature(grants: [])).status == 400)
        let file = directory.url.appendingPathComponent("packs/homebrew.json")
        #expect(try Data(contentsOf: file) == Data("{".utf8))
        let problems = try await send("GET", "content").body["problems"] as? [Any]
        #expect(problems?.count == 1)
    }

    @Test
    func refusesToAddToAPackThatIsNotUsed() async throws {
        let bad = feature(grants: [["type": "entry", "entry": "missing"]])
        let pack: [String: Any] = [
            "schemaVersion": 1,
            "id": "mine",
            "name": "Mine",
            "entries": [bad],
        ]
        try directory.write(
            JSONSerialization.data(withJSONObject: pack),
            path: "packs/homebrew.json",
        )
        let file = directory.url.appendingPathComponent("packs/homebrew.json")
        let before = try Data(contentsOf: file)
        #expect(try await save(feature(grants: [])).status == 400)
        #expect(try Data(contentsOf: file) == before)
    }

    @Test
    func listsContent() async throws {
        let entries = try #require(try await send("GET", "content").body["entries"] as? [[String: Any]])
        #expect(entries.count == ContentStore.srd.entries.count)
        let attributions = try await send("GET", "content").body["attributions"] as? [String]
        #expect(attributions?.count == 1 && attributions?[0].contains("Creative Commons") == true)
        let wind = entries.first { $0["id"] as? String == "srd:feature/second-wind" }
        #expect((wind?["resources"] as? [[String: String]])?.first?["id"] == "second-wind")
        let vocabulary = try await send("GET", "vocabulary").body
        let proficiencies = try #require(vocabulary["proficiencies"] as? [[String: String]])
        #expect(proficiencies.contains { $0["value"] == "tool.Dice Set" })
        #expect(proficiencies.contains { $0["value"] == "language.Dwarvish" })
    }

    private func change(_ file: String, _ change: (inout [String: Any]) -> Void) throws {
        let url = directory.url.appendingPathComponent(file)
        let data = try Data(contentsOf: url)
        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        change(&json)
        try directory.write(JSONSerialization.data(withJSONObject: json), path: file)
    }

    @Test
    func opensAndFixesBrokenEntries() async throws {
        let missing: [[String: Any]] = [["type": "entry", "entry": "gone"]]
        let ids = (0..<3).map { _ in UUID().uuidString }
        for id in ids { _ = try await save(feature(id: id, grants: [])) }
        try change("packs/homebrew.json") { pack in
            pack["entries"] = ids.enumerated().map { index, id in
                feature(id: id, grants: index < 2 ? missing : [])
            }
        }
        let broken = try await send("GET", "content").body["broken"] as? [[String: Any]]
        #expect(broken?.compactMap { $0["id"] as? String } == Array(ids[0..<2]))
        let opened = try await send("GET", "entries/\(ids[0])")
        #expect(opened.status == 200 && (opened.body["issues"] as? [Any])?.count == 1)
        #expect(try await send("GET", "entries/\(ids[2])").body["issues"] as? [String] == [])
        // One at a time.
        for id in ids[0..<2] {
            #expect(try await save(feature(id: id, grants: [])).status == 200)
        }
        #expect(try await send("GET", "entries/\(ids[2])").body["issues"] == nil)
    }

    @Test
    func savesThroughLinks() async throws {
        _ = try await save(feature(grants: []))
        let file = directory.url.appendingPathComponent("packs/homebrew.json")
        let target = directory.url.appendingPathComponent("elsewhere.json")
        try FileManager.default.moveItem(at: file, to: target)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: target)
        #expect(try await save(feature(grants: [])).status == 200)
        let path = try FileManager.default.destinationOfSymbolicLink(atPath: file.path)
        #expect(URL(fileURLWithPath: path).path == target.path)
    }
}
