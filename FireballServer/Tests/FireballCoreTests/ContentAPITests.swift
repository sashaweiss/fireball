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
            "details": ["kind": "classFeature"],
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
        let names = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
        return names.filter { $0.hasSuffix(".json") }.sorted()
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
        #expect(names("packs/homebrew") == ["homebrew.json"])

        let refused = try await send("DELETE", "entries/\(id)")
        #expect(refused.status == 400 && refused.body["error"] as? String == "Test still uses this")
        for unused in [user["id"]!, id] {
            #expect(try await send("DELETE", "entries/\(unused)").status == 200)
        }
        #expect(try await send("GET", "entries/\(id)").status == 404)
    }

    /// What a player makes from the sheet, and adds from the editor.
    @Test
    func addsSavedItemsToACharacter() async throws {
        let character = try await send("POST", "characters", ["name": "Keanu"]).body
        let path = "characters/\(try #require(character["id"] as? String))"
        let kinds: [String: String] = [
            "weapon": "srd:weapon/longsword",
            "armor": "srd:armor/leather-armor",
            "gear": "srd:magic-item/cloak-of-protection",
            "variant": "srd:magic-item/flame-tongue",
        ]
        var ids: [String] = []
        for (kind, original) in kinds {
            var copy = try await entry(original)
            let id = UUID().uuidString
            copy.merge(["id": id, "name": "My \(kind)", "copiedFrom": [original]]) { $1 }
            #expect(try await save(copy).status == 200)
            let bases = try await send("GET", "entries/\(id)").body["bases"] as? [[String: Any]]
            #expect((bases != nil) == (kind == "variant"))
            var change: [String: Any] = ["item": id, "quantity": 1]
            if let base = bases?.first?["id"] {
                #expect(try await send("POST", "\(path)/add-item", change).status == 400)
                change["base"] = base
            }
            #expect(try await send("POST", "\(path)/add-item", change).status == 200)
            ids.append(id)

            // Saving it again doesn't lose it, and changes its name there too.
            copy["name"] = "Better \(kind)"
            #expect(try await save(copy).status == 200)
            let sheet = try await send("GET", path).body
            let inventory = try #require(sheet["inventory"] as? [[String: Any]])
            #expect(inventory.map { $0["entry"] as? String } == ids)
            let name = try #require(inventory.last?["name"] as? String)
            #expect(name.hasPrefix("Better \(kind)"))
        }

        let notItem = feature(grants: [])
        #expect(try await save(notItem).status == 200)
        let refused = try await send(
            "POST",
            "\(path)/add-item",
            ["item": notItem["id"]!, "quantity": 1],
        )
        #expect(refused.status == 400)
        #expect(try await send("DELETE", path).status == 200)
        #expect(try await send("GET", path).status == 404)
        let late = try await send("POST", "\(path)/add-item", ["item": ids[0], "quantity": 1])
        #expect(late.status == 404)
    }

    @Test
    func keepsHomebrewInPacks() async throws {
        let first = try #require(try await send("POST", "packs", ["name": "Tides"]).body["id"] as? String)
        let second = try #require(try await send("POST", "packs", ["name": "Tides"]).body["id"] as? String)
        #expect(try await send("POST", "packs", ["name": " "]).status == 400)
        #expect(names("packs/homebrew") == ["tides-2.json", "tides.json"])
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
        #expect(names("removed") == ["tides.json"] && names("packs/homebrew") == ["tides-2.json"])
        #expect(try await send("POST", "packs/import/homebrew", file).status == 201)
        #expect(names("packs/homebrew") == ["reefs.json", "tides-2.json"])
        #expect(try await send("POST", "packs/replace", file).status == 200)
        #expect(names("packs/homebrew").count == 2 && names("removed").count == 2)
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
        let imported = try await send("POST", "packs/import/book", book())
        #expect(imported.status == 201, "\(imported.body)")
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
        #expect(try await send("POST", "packs/import/book", book()).status == 201)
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
        #expect(try await send("POST", "packs/import/book", book).status == 201)
        #expect(names("packs") == ["book-of-tides.json"])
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
        #expect(try await send("POST", "packs/import/book", broken).status == 400)
        broken["id"] = "srd"
        #expect(try await send("POST", "packs/import/book", broken).status == 400)
        #expect(try await send("DELETE", "packs/srd").status == 400)
        #expect(names("packs") == ["book-of-tides.json"])
    }

    // MARK: - Importing and copying packs

    private func pack(
        id: String = UUID().uuidString,
        name: String = "Reefs",
        entries: [[String: Any]] = [],
    ) -> [String: Any] {
        ["schemaVersion": 1, "id": id, "name": name, "entries": entries]
    }

    private func listed(_ id: Any?) async throws -> [String: Any]? {
        let list = try await send("GET", "packs").body
        #expect((list["problems"] as? [Any])?.isEmpty == true)
        return (list["packs"] as? [[String: Any]])?.first { $0["id"] as? String == id as? String }
    }

    /// The kind is what the player picked, whatever the IDs look like.
    @Test(arguments: ["book", "homebrew"], [true, false])
    func importsEitherKind(kind: String, isUUID: Bool) async throws {
        let id = isUUID ? UUID().uuidString : "reefs"
        let used = isUUID ? UUID().uuidString : "reefs:a"
        let file = pack(id: id, entries: [feature(id: used, grants: [])])
        let folder = kind == "book" ? "packs" : "packs/homebrew"

        let check = try await send("POST", "packs/check", file)
        #expect(check.status == 200 && check.body["name"] as? String == "Reefs")
        #expect(check.body["existing"] == nil && names(folder) == [])
        #expect(try await send("POST", "packs/replace", file).status == 400)
        #expect(try await send("POST", "packs/import", file).status != 200)
        #expect(try await send("POST", "packs/import/srd", file).status != 200)
        #expect(try await send("POST", "packs/import/\(kind)", file).status == 201)
        #expect(names("packs").count + names("packs/homebrew").count == 1)
        #expect(names(folder) == ["reefs.json"])
        #expect(try await listed(id)?["kind"] as? String == kind)

        // The other kind can't take its place, and neither can another file.
        for other in ["book", "homebrew"] {
            #expect(try await send("POST", "packs/import/\(other)", file).status == 400)
        }
        var changed = feature(id: used, grants: [])
        changed["name"] = "Changed"
        #expect(try await save(changed).status == (kind == "book" ? 400 : 200))
        let isHomebrew = try await send("GET", "entries/\(used)").body["isHomebrew"] as? Bool
        #expect(isHomebrew == (kind == "homebrew"))

        // Replacing it keeps its kind and its file, and keeps the old one.
        let newer = pack(id: id, name: "Reefs 2", entries: [feature(id: used, grants: [])])
        let existing = try await send("POST", "packs/check", newer).body["existing"]
        #expect((existing as? [String: Any])?["name"] as? String == "Reefs")
        #expect((existing as? [String: Any])?["isHomebrew"] as? Bool == (kind == "homebrew"))
        let before = names(folder)
        #expect(try await send("POST", "packs/replace", newer).status == 200)
        #expect(names(folder) == before && names("removed").count == 1)
        #expect(try await listed(id)?["kind"] as? String == kind)
        #expect(try await listed(id)?["name"] as? String == "Reefs 2")
        #expect(try await entry(used)["name"] as? String == "Test")

        // What uses it works while it's off.
        let user = feature(grants: [["type": "entry", "entry": used]])
        #expect(try await save(user).status == 200)
        let off: [String: Any] = ["packs": [id], "isEnabled": false]
        #expect(try await send("POST", "packs/enabled", off).status == 200)
        #expect(try await listed(id)?["isInUse"] as? Bool == false)
        #expect(try await send("GET", "entries/\(user["id"]!)").status == 200)
    }

    @Test
    func readsPacksInEitherFolder() async throws {
        let id = UUID().uuidString
        for (path, file) in [
            ("packs/book.json", pack(id: id, entries: [feature(grants: [])])),
            ("packs/homebrew/mine.json", pack(id: "mine", entries: [feature(id: "mine:a", grants: [])])),
        ] {
            try directory.write(try JSONSerialization.data(withJSONObject: file), path: path)
        }
        #expect(try await listed(id)?["kind"] as? String == "book")
        #expect(try await listed("mine")?["kind"] as? String == "homebrew")
        #expect(try await save(feature(id: "mine:a", grants: [])).status == 200)
    }

    /// Someone's pack might need another of theirs, whichever kind each is.
    @Test
    func booksCanReferToHomebrew() async throws {
        let used = UUID().uuidString
        let homebrew = pack(entries: [feature(id: used, grants: [])])
        let book = pack(name: "Tides", entries: [
            feature(grants: [["type": "entry", "entry": used]]),
        ])
        #expect(try await send("POST", "packs/check", book).status == 400)
        #expect(try await send("POST", "packs/import/homebrew", homebrew).status == 201)
        #expect(try await send("POST", "packs/import/book", book).status == 201)
        #expect(try await listed(book["id"])?["isInUse"] as? Bool == true)
    }

    /// Homebrew never stops a book that works without it.
    @Test
    func homebrewCannotBreakBooks() async throws {
        let grants: [[String: Any]] = [["type": "entry", "entry": "reefs:x"]]
        let book = pack(id: "tides", name: "Tides", entries: [feature(id: "tides:a", grants: grants)])
        try directory.write(
            try JSONSerialization.data(withJSONObject: book),
            path: "packs/tides.json",
        )
        let loop: [[String: Any]] = [["type": "entry", "entry": "tides:a"]]
        for entry in [
            feature(id: "reefs:y", grants: []),
            feature(id: "reefs:x", grants: loop),
            feature(id: "tides:a", grants: []),
        ] {
            let homebrew = pack(id: "reefs", entries: [entry])
            try directory.write(
                try JSONSerialization.data(withJSONObject: homebrew),
                path: "packs/homebrew/reefs.json",
            )
            let list = try await send("GET", "packs").body
            let packs = try #require(list["packs"] as? [[String: Any]])
            let tides = try #require(packs.first { $0["id"] as? String == "tides" })
            #expect(tides["isInUse"] as? Bool == true, "\(entry["id"] ?? "")")
        }
    }

    /// A book that needs homebrew comes after it.
    @Test
    func booksThatNeedHomebrewCannotBreakIt() throws {
        func read(_ id: String, _ entry: String, uses used: String? = nil) throws -> Pack {
            let grants = used.map { [["type": "entry", "entry": $0]] } ?? []
            let file = pack(id: id, name: id, entries: [feature(id: entry, grants: grants)])
            let data = try JSONSerialization.data(withJSONObject: file)
            return try StrictJSON.read(Pack.self, data: data)
        }
        let used = UUID().uuidString
        let content = Content(
            srd: ContentStore.srd,
            books: [try read("tides", "tides:a", uses: used)],
            homebrew: [try read("reefs", "reefs:a", uses: "tides:z"), try read("base", used)],
        )
        #expect(content.packs.dropFirst().map { $0.id } == ["reefs", "base", "tides"])
        #expect(content.bookIDs == ["srd", "tides"])
        let without = Content(
            srd: ContentStore.srd,
            books: [try read("tides", "tides:a", uses: used)],
            homebrew: [try read("base", used)],
        )
        #expect(without.problems == [] && without.bookIDs == ["srd", "tides"])
    }

    /// Homebrew that lacks what a book refers to doesn't stop its import.
    @Test
    func checksWhetherEitherKindWorks() async throws {
        let homebrew = pack(id: "reefs", entries: [feature(id: "reefs:y", grants: [])])
        let grants: [[String: Any]] = [["type": "entry", "entry": "reefs:x"]]
        let book = pack(id: "tides", name: "Tides", entries: [feature(id: "tides:a", grants: grants)])
        #expect(try await send("POST", "packs/import/homebrew", homebrew).status == 201)
        #expect(try await send("POST", "packs/check", book).status == 200)
        #expect(try await send("POST", "packs/import/book", book).status == 201)
    }

    /// The book's file is broken, so the other one is used, and can be edited.
    @Test
    func usesHomebrewInsteadOfABrokenBookWithItsID() async throws {
        let missing: [[String: Any]] = [["type": "entry", "entry": "tides:missing"]]
        for (path, grants) in [("packs/tides.json", missing), ("packs/homebrew/tides.json", [])] {
            let file = pack(id: "tides", entries: [feature(id: "tides:a", grants: grants)])
            try directory.write(try JSONSerialization.data(withJSONObject: file), path: path)
        }
        let used = try await send("GET", "entries/tides:a").body
        #expect(used["isHomebrew"] as? Bool == true)
    }

    @Test
    func deletesEntriesWhoseIDsStartOthers() async throws {
        let link = feature(id: "tides:c", grants: []).merging(["text": "[A](tides:a-b)"]) { $1 }
        let file = pack(id: "tides", entries: [
            feature(id: "tides:a", grants: []),
            feature(id: "tides:a-b", grants: []),
            link,
        ])
        #expect(try await send("POST", "packs/import/homebrew", file).status == 201)
        #expect(try await send("DELETE", "entries/tides:a").status == 200)
        #expect(try await send("DELETE", "entries/tides:a-b").status == 400)
    }

    @Test(arguments: ["../entries/x", "a/b", "a?b", "..", "", "check", "import"])
    func refusesPackIDsThatPathsCannotHave(id: String) async throws {
        #expect(try await send("POST", "packs/check", pack(id: id)).status == 400)
        #expect(try await send("POST", "packs/import/book", pack(id: id)).status == 400)
    }

    @Test
    func blamesTheRightPackWhenReplacing() async throws {
        let grants: [[String: Any]] = [["type": "entry", "entry": "reefs:x"]]
        let whole = pack(id: "reefs", entries: [feature(id: "reefs:x", grants: [])])
        let user = pack(id: "tides", name: "Tides", entries: [feature(id: "tides:a", grants: grants)])
        for file in [whole, user] {
            #expect(try await send("POST", "packs/import/book", file).status == 201)
        }
        let partial = pack(id: "reefs", entries: [feature(id: "reefs:y", grants: [])])
        let error = try await send("POST", "packs/check", partial).body["error"] as? String
        #expect(error?.hasPrefix("This would break others: Tides: ") == true)
    }

    @Test
    func copiesPacksWithLongNamesAndAttributions() async throws {
        let name = String(repeating: "a", count: 300)
        var file = pack(id: "long", name: name, entries: [feature(id: "long:a", grants: [])])
        file["attribution"] = "By Ana"
        #expect(try await send("POST", "packs/import/book", file).status == 201)
        #expect(try await send("POST", "packs/long/copy").status == 201)
        let shown = try await send("GET", "content").body["attributions"] as? [String]
        #expect(shown?.count { $0 == "By Ana" } == 1)
    }

    @Test
    func refusesBrokenPacksWithTheNameOfAnother() async throws {
        let missing = UUID().uuidString
        func broken(_ id: String) -> [String: Any] {
            pack(id: id, entries: [feature(grants: [["type": "entry", "entry": missing]])])
        }
        let data = try JSONSerialization.data(withJSONObject: broken("first"))
        try directory.write(data, path: "packs/first.json")
        #expect(try await send("POST", "packs/check", broken("second")).status == 400)
        #expect(try await send("POST", "packs/import/book", broken("second")).status == 400)
        #expect(names("packs") == ["first.json"])
    }

    @Test
    func copiesPacks() async throws {
        let used = "reefs:a"
        var original = pack(id: "reefs", entries: [
            feature(id: used, grants: []),
            feature(id: "reefs:b", grants: [["type": "entry", "entry": used]]),
        ])
        original["author"] = "Ana"
        #expect(try await send("POST", "packs/import/book", original).status == 201)
        let file = directory.url.appendingPathComponent("packs/reefs.json")
        let saved = try Data(contentsOf: file)

        var ids: [String] = []
        for name in ["Reefs (copy)", "Reefs (copy 2)"] {
            let made = try await send("POST", "packs/reefs/copy")
            #expect(made.status == 201 && made.body["name"] as? String == name)
            ids.append(try #require(made.body["id"] as? String))
        }
        #expect(names("packs/homebrew") == ["reefs-copy-2.json", "reefs-copy.json"])
        #expect(try Data(contentsOf: file) == saved)
        #expect(try await listed(ids[0])?["kind"] as? String == "homebrew")
        #expect(try await listed(ids[0])?["author"] as? String == "Ana")

        // Its entries can be changed without changing the original's.
        let copy = try await send("GET", "packs/\(ids[0])/file").body
        var first = try #require((copy["entries"] as? [[String: Any]])?.first)
        #expect(first["copiedFrom"] as? [String] == [used])
        first["name"] = "Changed"
        #expect(try await save(first).status == 200)
        #expect(try await entry(used)["name"] as? String == "Test")

        // A copy of homebrew, and of one that's off, which stays off.
        let off: [String: Any] = ["packs": [ids[0], "reefs"], "isEnabled": false]
        #expect(try await send("POST", "packs/enabled", off).status == 200)
        let again = try await send("POST", "packs/\(ids[0])/copy").body
        #expect(again["name"] as? String == "Reefs (copy) (copy)")
        #expect(try await listed(again["id"])?["isInUse"] as? Bool == true)
        #expect(try await listed(ids[0])?["isEnabled"] as? Bool == false)

        // Copies work without the original.
        #expect(try await send("POST", "packs/enabled", [
            "packs": ["reefs"],
            "isEnabled": true,
        ]).status == 200)
        #expect(try await send("DELETE", "packs/reefs").status == 200)
        #expect(try await listed(again["id"])?["isInUse"] as? Bool == true)

        for id in ["srd", "nope"] {
            #expect(try await send("POST", "packs/\(id)/copy").status == 400)
        }
    }

    /// What a copied pack needs from others stays as it is.
    @Test
    func copiesPacksThatNeedOthers() async throws {
        let used = UUID().uuidString
        let base = pack(name: "Base", entries: [feature(id: used, grants: [])])
        let user = pack(id: "tides", name: "Tides", entries: [
            feature(id: "tides:a", grants: [
                ["type": "entry", "entry": used],
                ["type": "entry", "entry": "missing:book"],
            ]),
        ])
        #expect(try await send("POST", "packs/import/book", base).status == 201)
        #expect(try await send("POST", "packs/import/book", user).status == 201)
        func grants(_ id: Any?) async throws -> [String?] {
            let file = try await send("GET", "packs/\(id ?? "")/file").body
            let entry = try #require((file["entries"] as? [[String: Any]])?.first)
            return try #require(entry["grants"] as? [[String: Any]]).map { $0["entry"] as? String }
        }
        let copy = try await send("POST", "packs/tides/copy")
        #expect(copy.status == 201, "\(copy.body)")
        #expect(try await grants(copy.body["id"]) == [used, "missing:book"])

        let off: [String: Any] = ["packs": [base["id"]!], "isEnabled": false]
        #expect(try await send("POST", "packs/enabled", off).status == 200)
        let second = try await send("POST", "packs/tides/copy")
        #expect(second.status == 201, "\(second.body)")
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
        #expect(names("packs/homebrew").isEmpty)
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
    func keepsFeaturesWhenWhatGivesThemIsDeleted() async throws {
        let ids = (0..<2).map { _ in UUID().uuidString }
        let saved = try await save(
            feature(id: ids[0], grants: [["type": "entry", "entry": ids[1]]]),
            feature(id: ids[1], grants: []),
        )
        #expect(saved.status == 200, "\(saved.body)")
        #expect(try await send("DELETE", "entries/\(ids[1])").status == 400)
        #expect(try await send("DELETE", "entries/\(ids[0])").status == 200)
        #expect(try await send("GET", "entries/\(ids[1])").status == 200)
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
        try directory.write(Data("{".utf8), path: "packs/homebrew/homebrew.json")
        #expect(try await save(feature(grants: [])).status == 400)
        let file = directory.url.appendingPathComponent("packs/homebrew/homebrew.json")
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
            path: "packs/homebrew/homebrew.json",
        )
        let file = directory.url.appendingPathComponent("packs/homebrew/homebrew.json")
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
        try change("packs/homebrew/homebrew.json") { pack in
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
        let file = directory.url.appendingPathComponent("packs/homebrew/homebrew.json")
        let target = directory.url.appendingPathComponent("elsewhere.json")
        try FileManager.default.moveItem(at: file, to: target)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: target)
        #expect(try await save(feature(grants: [])).status == 200)
        let path = try FileManager.default.destinationOfSymbolicLink(atPath: file.path)
        #expect(URL(fileURLWithPath: path).path == target.path)
    }
}
