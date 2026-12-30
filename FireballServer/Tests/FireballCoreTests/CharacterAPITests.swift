import Foundation
import Testing
@testable import FireballCore

/// Goes through the router, as the browser does.
struct CharacterAPITests {
    private let directory: TemporaryDirectory
    private let router: Router
    private let fighter: PlayerCharacter

    init() async throws {
        directory = try TemporaryDirectory()
        router = Router(version: "9.9.9", directory: directory.url)
        fighter = try exampleFighter()
        try await CharacterStore(directory: directory.url).add(fighter)
        try directory.write(fixture("homebrew"), path: "packs/homebrew/tides.json")
    }

    private func send(_ method: String, _ uri: String, _ body: String = "") async -> Response {
        await router.handle(Request(
            method: method,
            uri: "/api/\(uri)",
            headers: ["host": "localhost"],
            body: Data(body.utf8),
        ))
    }

    /// Makes a change that should work, and returns the new sheet.
    private func change(_ name: String, _ body: String) async throws -> [String: Any] {
        let response = await send("POST", "characters/\(fighter.id)/\(name)", body)
        let text = String(decoding: response.body, as: UTF8.self)
        try #require(response.status == 200, "\(name) \(body): \(text)")
        return try #require(JSONSerialization.jsonObject(with: response.body) as? [String: Any])
    }

    private func rejects(_ name: String, _ body: String) async -> Bool {
        let before = try? await CharacterStore(directory: directory.url).character(id: fighter.id)
        let response = await send("POST", "characters/\(fighter.id)/\(name)", body)
        let after = try? await CharacterStore(directory: directory.url).character(id: fighter.id)
        return response.status == 400 && before == after
    }

    private func hitPoints(_ sheet: [String: Any]) -> [Int] {
        let values = sheet["hitPoints"] as? [String: Any]
        return [values?["current"] as? Int ?? -1, values?["temporary"] as? Int ?? -1]
    }

    private func used(_ sheet: [String: Any], _ name: String) -> Int? {
        let resources = sheet["resources"] as? [[String: Any]]
        return resources?.first { $0["name"] as? String == name }?["used"] as? Int
    }

    private func total(_ sheet: [String: Any], _ key: String) -> Int? {
        (sheet[key] as? [String: Any])?["total"] as? Int
    }

    private func item(_ index: Int) -> String { fighter.inventory[index].id.uuidString }

    // MARK: - Characters

    @Test
    func createsListsAndDeletes() async throws {
        let created = await send("POST", "characters", #"{"name": "Ada"}"#)
        #expect(created.status == 201)
        let list = String(decoding: await send("GET", "characters").body, as: UTF8.self)
        #expect(list.contains(#""description":"Hill Dwarf Fighter 1""#) && list.contains("Ada"))
        #expect(await send("POST", "characters", #"{"name": " "}"#).status == 400)
        #expect(await send("POST", "characters", "{}").status == 400)
        let bard = #"{"name": "Bo", "classes": [{"id": "srd:class/bard", "level": 2}]}"#
        let withClass = await send("POST", "characters", bard)
        #expect(withClass.status == 201)
        #expect(String(decoding: withClass.body, as: UTF8.self).contains(#""name":"Bard""#))
        #expect(await send("DELETE", "characters/\(fighter.id)").status == 200)
        #expect(await send("GET", "characters/\(fighter.id)").status == 404)
        #expect(await send("GET", "characters/nope").status == 404)
        #expect(await send("POST", "characters/\(UUID())/equip", "{}").status == 400)
    }

    @Test
    func servesEntries() async {
        #expect(await send("GET", "entries/srd:rule/short-rest").status == 200)
        #expect(await send("GET", "entries/srd:nope").status == 404)
    }

    @Test
    func savesLayouts() async throws {
        #expect(fighter.layout == nil)
        // Blocks from other versions are kept.
        let layout = #"{"left": ["notes", "pets"], "middle": [], "right": ["spells"]}"#
        let sheet = try await change("layout", #"{"layout": \#(layout)}"#)
        #expect((sheet["layout"] as? [String: [String]])?["left"] == ["notes", "pets"])
        let store = CharacterStore(directory: directory.url)
        #expect(try await store.character(id: fighter.id).layout == SheetLayout(
            left: [.known(.notes), .unknown("pets")],
            middle: [],
            right: [.known(.spells)],
        ))
        #expect(await rejects("layout", #"{"layout": {"left": []}}"#))
        #expect(try await change("layout", "{}")["layout"] == nil)
        #expect(try await store.character(id: fighter.id) == fighter)
    }

    // MARK: - Equipment

    @Test
    func keepsNotesOnItems() async throws {
        let store = CharacterStore(directory: directory.url)
        func update(_ fields: String) async throws -> [String?] {
            let sheet = try await change("item", #"{"item": "\#(item(0))", \#(fields)}"#)
            let first = (sheet["inventory"] as? [[String: Any]])?.first
            let saved = try await store.character(id: fighter.id).inventory[0]
            #expect(first?["note"] as? String == saved.note)
            return [first?["note"] as? String, (first?["quantity"] as? Int).map { "\($0)" }]
        }
        #expect(fighter.inventory.allSatisfy { $0.note == nil })
        #expect(try await update(#""note": " <b>Dented</b>\n\nBy a giant \n""#)
            == ["<b>Dented</b>\n\nBy a giant", "1"])
        #expect(try await update(#""quantity": 2"#) == ["<b>Dented</b>\n\nBy a giant", "2"])
        #expect(try await update(#""quantity": 3, "note": "Old""#) == ["Old", "3"])
        // Neither changes if one can't.
        #expect(await rejects("item", #"{"item": "\#(item(0))", "quantity": -1, "note": "New"}"#))
        #expect(await rejects("item", #"{"item": "\#(UUID())", "note": "New"}"#))
        #expect(try await update(#""note": " \n", "quantity": 1"#) == [nil, "1"])
        #expect(try await store.character(id: fighter.id) == fighter)
    }

    /// What's in each tab, by name, and what's carried.
    private func contents(_ sheet: [String: Any]) -> [String: [String]] {
        let tabs = sheet["inventoryTabs"] as? [[String: Any]] ?? []
        var names: [String: String] = [:]
        for tab in tabs { names[tab["id"] as? String ?? ""] = tab["name"] as? String }
        let items = sheet["inventory"] as? [[String: Any]] ?? []
        return Dictionary(grouping: items) { item in
            (item["tab"] as? String).map { names[$0] ?? "missing" } ?? "Carried"
        }.mapValues { $0.compactMap { $0["name"] as? String } }
    }

    private func tab(_ sheet: [String: Any], _ name: String) throws -> [String: Any] {
        let tabs = sheet["inventoryTabs"] as? [[String: Any]]
        return try #require(tabs?.first { $0["name"] as? String == name })
    }

    @Test
    func keepsItemsInTabs() async throws {
        let store = CharacterStore(directory: directory.url)
        let empty = try await change("inventory-tabs", #"{"tabs": [{"name": " Bag "}, {"name": "Camp"}]}"#)
        #expect(contents(empty) == ["Carried": ["Chain Mail", "Shield", "Longsword"]])
        #expect(empty["carriedWeight"] as? Double == 64)
        let bag = try #require(try tab(empty, "Bag")["id"] as? String)
        let camp = try #require(try tab(empty, "Camp")["id"] as? String)

        // Moving the shield takes it off, and nothing else changes.
        let move = #"{"item": "\#(item(1))", "move": {"tab": "\#(bag)"}}"#
        let moved = try await change("item", move)
        #expect(contents(moved) == ["Carried": ["Chain Mail", "Longsword"], "Bag": ["Shield"]])
        #expect(total(moved, "armorClass") == 17)
        #expect(moved["carriedWeight"] as? Double == 58)
        #expect(try tab(moved, "Bag")["weight"] as? Double == 6)
        // Changing something else leaves it there.
        #expect(contents(try await change("item", #"{"item": "\#(item(1))", "note": "Dented"}"#))
            == contents(moved))
        // Equipping it takes it out.
        let equipped = try await change("equip", #"{"item": "\#(item(1))", "isEquipped": true}"#)
        #expect(contents(equipped) == contents(empty))
        #expect(total(equipped, "armorClass") == 19)

        // Items can go right into a tab, and back.
        let add = #"{"item": "srd:weapon/dagger", "quantity": 2, "tab": "\#(camp)"}"#
        let added = try await change("add-item", add)
        #expect(contents(added)["Camp"] == ["Dagger"])
        _ = try await change("item", move)

        // Renaming and reordering keeps what's inside; removing doesn't lose it.
        let tabs = #"{"tabs": [{"id": "\#(camp)", "name": "Wagon"}, {"id": "\#(bag)", "name": "Bag"}]}"#
        let renamed = try await change("inventory-tabs", tabs)
        #expect(contents(renamed)["Wagon"] == ["Dagger"] && contents(renamed)["Bag"] == ["Shield"])
        let fewer = try await change("inventory-tabs", #"{"tabs": [{"id": "\#(bag)", "name": "Bag"}]}"#)
        #expect(contents(fewer)
            == ["Carried": ["Chain Mail", "Longsword", "Dagger"], "Bag": ["Shield"]])
        let back = try await change("item", #"{"item": "\#(item(1))", "move": {}}"#)
        #expect(contents(back)["Bag"] == nil)
        _ = try await change("inventory-tabs", #"{"tabs": []}"#)
        #expect(try await store.character(id: fighter.id).inventoryTabs == nil)
    }

    @Test
    func rejectsBrokenTabs() async throws {
        let sheet = try await change("inventory-tabs", #"{"tabs": [{"name": "Bag"}]}"#)
        let bag = try #require(try tab(sheet, "Bag")["id"] as? String)
        for tabs in [
            #"{"name": " "}"#,
            #"{"id": "\#(UUID())", "name": "Camp"}"#,
            #"{"id": "\#(bag)", "name": "A"}, {"id": "\#(bag)", "name": "B"}"#,
        ] {
            #expect(await rejects("inventory-tabs", #"{"tabs": [\#(tabs)]}"#), "\(tabs)")
        }
        let nowhere = #""tab": "\#(UUID())""#
        #expect(await rejects("item", #"{"item": "\#(item(1))", "move": {\#(nowhere)}}"#))
        #expect(await rejects("add-item", #"{"item": "srd:weapon/dagger", "quantity": 1, \#(nowhere)}"#))
    }

    /// A file that's been edited can have an item in a tab that's gone.
    @Test
    func carriesItemsInMissingTabs() throws {
        var character = fighter
        character.inventory[0].tab = UUID()
        let sheet = Sheet.derive(character: character, content: Content(srd: ContentStore.srd))
        #expect(sheet.inventory[0].tab == nil && sheet.carriedWeight == 64)
    }

    @Test
    func keepsItemsThatAreOnlyText() async throws {
        let sheet = try await change("add-text-item", #"{"name": " A brass key "}"#)
        let items = try #require(sheet["inventory"] as? [[String: Any]])
        let key = try #require(items.last)
        #expect(key["name"] as? String == "A brass key" && key["entry"] == nil)
        #expect(key["weight"] as? Double == 0 && key["canEquip"] as? Bool == false)
        let id = try #require(key["id"] as? String)

        let renamed = try await change("item", #"{"item": "\#(id)", "name": "Two keys", "quantity": 2}"#)
        let updated = (renamed["inventory"] as? [[String: Any]])?.last
        #expect(updated?["name"] as? String == "Two keys" && updated?["quantity"] as? Int == 2)

        #expect(await rejects("add-text-item", #"{"name": " "}"#))
        #expect(await rejects("item", #"{"item": "\#(id)", "name": ""}"#))
        #expect(await rejects("item", #"{"item": "\#(item(1))", "name": "Shield"}"#))
        #expect(await rejects("equip", #"{"item": "\#(id)", "isEquipped": true}"#))
        #expect(await rejects("attune", #"{"item": "\#(id)", "isAttuned": true}"#))

        // It survives being saved and read again.
        let saved = try await CharacterStore(directory: directory.url).character(id: fighter.id)
        #expect(saved.inventory.last?.name == "Two keys" && saved.inventory.last?.item == nil)
        let removed = try await change("item", #"{"item": "\#(id)", "quantity": 0}"#)
        #expect((removed["inventory"] as? [[String: Any]])?.count == fighter.inventory.count)
    }

    @Test
    func keepsBackstoryDescriptionAndTheOpenTab() async throws {
        let sheet = try await change(
            "profile",
            #"{"backstory": "Raised by wolves.", "description": "Tall.", "notesTab": "backstory"}"#,
        )
        #expect(sheet["backstory"] as? String == "Raised by wolves.")
        #expect(sheet["description"] as? String == "Tall." && sheet["notesTab"] as? String == "backstory")
        let saved = try await CharacterStore(directory: directory.url).character(id: fighter.id)
        #expect(saved.backstory == "Raised by wolves." && saved.notesTab == .backstory)

        let cleared = try await change("profile", #"{"backstory": ""}"#)
        #expect(cleared["backstory"] == nil && cleared["description"] as? String == "Tall.")
        #expect(await rejects("profile", #"{"notesTab": "spells"}"#))
    }

    @Test
    func keepsImagesInFilesAndExportsThemInside() async throws {
        let png = "data:image/png;base64,\(Data([0x89, 0x50, 0x4E, 0x47, 1, 2]).base64EncodedString())"
        let sheet = try await change(
            "appearance",
            ##"{"theme": "dark", "accent": "#3a7bd5", "portrait": "\##(png)"}"##,
        )
        let appearance = try #require(sheet["appearance"] as? [String: Any])
        let name = try #require(appearance["portrait"] as? String)
        #expect(CharacterImages.isName(name) && name.hasSuffix(".png"))
        #expect(appearance["theme"] as? String == "dark")
        let image = await send("GET", "images/\(name)")
        #expect(image.status == 200 && image.contentType == "image/png" && image.body.count == 6)

        // The export has the image itself, and importing a copy makes a new file.
        let export = await send("GET", "characters/\(fighter.id)/file")
        let exported = try PlayerCharacter.read(data: export.body)
        #expect(exported.appearance?.portrait == png)
        let copied = await send("POST", "characters/copy", String(decoding: export.body, as: UTF8.self))
        let copy = try JSONSerialization.jsonObject(with: copied.body) as? [String: Any]
        let copyID = try #require((copy?["id"] as? String).flatMap { UUID(uuidString: $0) })
        let copyPortrait = try await CharacterStore(directory: directory.url)
            .character(id: copyID).appearance?.portrait
        #expect(copyPortrait != name && copyPortrait.map { CharacterImages.isName($0) } == true)

        // Removing it deletes its file.
        _ = try await change("appearance", ##"{"accent": "#3a7bd5"}"##)
        #expect(await send("GET", "images/\(name)").status == 404)
        let cleared = try await change("appearance", "{}")
        #expect(cleared["appearance"] == nil)

        #expect(await rejects("appearance", #"{"accent": "blue"}"#))
        #expect(await rejects("appearance", #"{"portrait": "../fighter.json"}"#))
        #expect(await rejects("appearance", #"{"portrait": "data:text/plain;base64,aGk="}"#))
        #expect(await send("GET", "images/..%2Ffighter.json").status == 404)
    }

    @Test
    func rejectsItemsWithoutAnItemOrAName() throws {
        for item in [#""item": "srd:weapon/dagger", "name": "Dagger""#, ""] {
            var json = try JSONSerialization.jsonObject(with: StrictJSON.write(fighter)) as! [String: Any]
            var inventory = json["inventory"] as! [[String: Any]]
            var first = try JSONSerialization.jsonObject(
                with: Data("{\(item)}".utf8),
            ) as! [String: Any]
            first.merge(inventory[0].filter { $0.key != "item" }) { new, _ in new }
            inventory[0] = first
            json["inventory"] = inventory
            let data = try JSONSerialization.data(withJSONObject: json)
            #expect(throws: ContentError.self) { try PlayerCharacter.read(data: data) }
        }
    }

    @Test
    func equips() async throws {
        let bare = try await change("equip", #"{"item": "\#(item(1))", "isEquipped": false}"#)
        #expect(total(bare, "armorClass") == 17)
        let shielded = try await change("equip", #"{"item": "\#(item(1))", "isEquipped": true}"#)
        #expect(total(shielded, "armorClass") == 19)

        // A second shield or suit of armor has to wait.
        for entry in ["srd:armor/shield", "srd:armor/chain-mail"] {
            let sheet = try await change("add-item", #"{"item": "\#(entry)", "quantity": 1}"#)
            let added = (sheet["inventory"] as? [[String: Any]])?.last?["id"] as? String ?? ""
            #expect(await rejects("equip", #"{"item": "\#(added)", "isEquipped": true}"#))
        }
        #expect(await rejects("equip", #"{"item": "\#(UUID())", "isEquipped": true}"#))
    }

    @Test
    func attunesToThreeItemsAtMost() async throws {
        let glaive = "0b9f2c52-5a0e-4f43-8d6b-6f1d0c5b1a04"
        for index in 0..<4 {
            let sheet = try await change("add-item", #"{"item": "\#(glaive)", "quantity": 1}"#)
            let added = (sheet["inventory"] as? [[String: Any]])?.last?["id"] as? String ?? ""
            let body = #"{"item": "\#(added)", "isAttuned": true}"#
            if index < 3 {
                _ = try await change("attune", body)
            } else {
                #expect(await rejects("attune", body))
            }
        }
        #expect(await rejects("attune", #"{"item": "\#(item(0))", "isAttuned": true}"#))
    }

    @Test
    func changesQuantities() async throws {
        let more = try await change("item", #"{"item": "\#(item(2))", "quantity": 3}"#)
        #expect((more["inventory"] as? [[String: Any]])?[2]["quantity"] as? Int == 3)
        let gone = try await change("item", #"{"item": "\#(item(2))", "quantity": 0}"#)
        #expect((gone["inventory"] as? [Any])?.count == 2)
        #expect(await rejects("item", #"{"item": "\#(item(0))", "quantity": -1}"#))
        #expect(await rejects("add-item", #"{"item": "srd:feature/defense", "quantity": 1}"#))
        #expect(await rejects("add-item", #"{"item": "srd:armor/shield", "quantity": 0}"#))
    }

    // MARK: - Hit points, resources, and rests

    @Test
    func maximumHitPointsChange() async throws {
        let name = "maximum-hit-points"
        #expect(hitPoints(try await change(name, #"{"modifier": 5}"#)) == [19, 0])
        // Healing goes up to the new maximum.
        #expect(hitPoints(try await change("hit-points", #"{"kind": "damage", "amount": 6}"#)) == [13, 0])
        #expect(hitPoints(try await change("hit-points", #"{"kind": "healing", "amount": 99}"#)) == [19, 0])
        #expect(hitPoints(try await change(name, #"{"modifier": 5, "override": 30}"#)) == [30, 0])
        // Resting doesn't clear them.
        #expect(hitPoints(try await change("rest", #"{"kind": "long"}"#)) == [30, 0])
        #expect(await rejects(name, #"{"override": 0}"#))
        #expect(await rejects(name, #"{"modifier": 99999}"#))
        #expect(hitPoints(try await change(name, "{}")) == [14, 0])
        let saved = try await CharacterStore(directory: directory.url).character(id: fighter.id)
        #expect(saved.hitPointModifier == nil && saved.hitPointOverride == nil)
    }

    @Test
    func rolledHitPointsAreSaved() async throws {
        func classes(_ level: Int, _ hitPoints: String) -> String {
            #"{"classes": [{"id": "srd:class/fighter", "level": \#(level), "hitPoints": \#(hitPoints)}]}"#
        }
        // 14 at 1st level, and Constitution and Dwarven Toughness give 4 each.
        #expect(hitPoints(try await change("profile", classes(2, #"{"2": 9}"#))) == [27, 0])
        #expect(hitPoints(try await change("profile", classes(1, #"{"2": 9}"#))) == [14, 0])
        #expect(hitPoints(try await change("profile", classes(2, #"{"2": 9}"#))) == [27, 0])
        #expect(await rejects("profile", classes(2, #"{"2": 0}"#)))
        #expect(await rejects("profile", classes(2, #"{"21": 5}"#)))
        #expect(hitPoints(try await change("profile", classes(2, "{}"))) == [24, 0])
        let saved = try await CharacterStore(directory: directory.url).character(id: fighter.id)
        #expect(saved.classes[0].hitPoints == nil)
    }

    @Test
    func damageUsesTemporaryHitPointsFirst() async throws {
        #expect(hitPoints(try await change("hit-points", #"{"kind": "temporary", "amount": 5}"#)) == [14, 5])
        #expect(hitPoints(try await change("hit-points", #"{"kind": "damage", "amount": 8}"#)) == [11, 0])
        #expect(hitPoints(try await change("hit-points", #"{"kind": "healing", "amount": 99}"#)) == [14, 0])
        #expect(hitPoints(try await change("hit-points", #"{"kind": "damage", "amount": 99}"#)) == [0, 0])
        #expect(hitPoints(try await change("hit-points", #"{"kind": "healing", "amount": 1}"#)) == [1, 0])
        #expect(await rejects("hit-points", #"{"kind": "damage", "amount": -1}"#))
        #expect(await rejects("hit-points", #"{"kind": "damage"}"#))
    }

    @Test
    func secondWindAndRests() async throws {
        let use = #"{"action": "srd:feature/second-wind#heal", "healing": 4}"#
        _ = try await change("hit-points", #"{"kind": "damage", "amount": 10}"#)
        #expect(hitPoints(try await change("use", use)) == [8, 0])
        #expect(await rejects("use", use))

        // A short rest restores it, and spends Hit Dice.
        let rest = #"{"kind": "short", "hitDice": {"srd:class/fighter": 1}, "healing": 1}"#
        let rested = try await change("rest", rest)
        #expect(used(rested, "Second Wind") == 0)
        #expect(hitPoints(rested) == [9, 0])
        #expect(await rejects("rest", rest))

        // A long rest restores everything.
        let slept = try await change("rest", #"{"kind": "long"}"#)
        #expect(used(slept, "Second Wind") == 0)
        #expect(hitPoints(slept) == [14, 0])
        let classes = slept["classes"] as? [[String: Any]]
        #expect(classes?.first?["hitDiceUsed"] as? Int == 0)

        _ = try await change("hit-points", #"{"kind": "damage", "amount": 99}"#)
        #expect(await rejects("rest", #"{"kind": "long"}"#))
    }

    @Test
    func setsResources() async throws {
        let id = "srd:feature/second-wind#second-wind"
        let sheet = try await change("resource", #"{"resource": "\#(id)", "used": 1}"#)
        #expect(used(sheet, "Second Wind") == 1)
        #expect(await rejects("resource", #"{"resource": "\#(id)", "used": 2}"#))
        #expect(await rejects("resource", #"{"resource": "srd:x#y", "used": 1}"#))
        #expect(await rejects("use", #"{"action": "srd:feature/second-wind#heal"}"#))
    }

    // MARK: - Choices and profile

    @Test
    func changesProfileAndAnswers() async throws {
        let profile = #"{"name": "Bo", "classes": [{"id": "srd:class/fighter", "level": 4}]}"#
        let sheet = try await change("profile", profile)
        #expect(sheet["name"] as? String == "Bo" && sheet["level"] as? Int == 4)
        for body in [
            #"{"name": ""}"#,
            #"{"race": "srd:class/fighter"}"#,
            #"{"coins": {"platinum": 0, "gold": -1, "electrum": 0, "silver": 0, "copper": 0}}"#,
            #"{"coins": {"gold": 1}}"#,
            #"{"copper": 1}"#,
            #"{"classes": [{"id": "srd:class/fighter", "level": 21}]}"#,
            #"{"nmae": "x"}"#,
            #"{"baseAbilities": {"str": 10}}"#,
        ] {
            #expect(await rejects("profile", body), "\(body)")
        }

        let cleared = try await change(
            "answer",
            #"{"choice": "srd:feature/fighter-fighting-style#picks", "answer": []}"#,
        )
        #expect(total(cleared, "armorClass") == 18)
    }

    @Test
    func setsOwnGrants() async throws {
        let grant = #"{"type": "modifier", "stat": "speed.walk", "operation": "add", "amount": "10"}"#
        #expect(total(try await change("grants", #"{"grants": [\#(grant)]}"#), "speed") == 35)
        let broken = grant.replacingOccurrences(of: "10", with: "scale(x)")
        #expect(await rejects("grants", #"{"grants": [\#(broken)]}"#))
    }

    @Test
    func exportsAndImports() async throws {
        func body(_ response: Response) throws -> [String: Any] {
            try #require(JSONSerialization.jsonObject(with: response.body) as? [String: Any])
        }
        _ = try await change("profile", #"{"name": "Zoë \"Zo\" Ash"}"#)
        let response = await send("GET", "characters/\(fighter.id)/file")
        #expect(response.headers["Content-Disposition"]
            == #"attachment; filename="Zo_ Zo Ash.json"; filename*=UTF-8''Zo%C3%AB%20Zo%20Ash.json"#)
        let file = String(decoding: response.body, as: UTF8.self)

        _ = try await change("hit-points", #"{"kind": "damage", "amount": 3}"#)
        let store = CharacterStore(directory: directory.url)
        let asked = try body(await send("POST", "characters/import", file))
        #expect(asked["isAdded"] as? Bool == false)
        #expect(asked["existing"] as? String == #"Zoë "Zo" Ash"#)
        #expect(try await store.character(id: fighter.id).damageTaken == fighter.damageTaken + 3)

        let copied = try body(await send("POST", "characters/copy", file))
        #expect(copied["isAdded"] as? Bool == true)
        #expect(copied["name"] as? String == #"Zoë "Zo" Ash (copy)"#)
        #expect(await store.all().characters.count == 2)

        #expect(await send("POST", "characters/replace", file).status == 200)
        #expect(await store.all().characters.count == 2)
        #expect(try await store.character(id: fighter.id).damageTaken == fighter.damageTaken)

        #expect(await send("DELETE", "characters/\(fighter.id)").status == 200)
        let added = try body(await send("POST", "characters/import", file))
        #expect(added["isAdded"] as? Bool == true && added["existing"] == nil)
        #expect(await store.all().characters.count == 2)
    }

    @Test
    func rejectsImportsThatArentCharacters() async throws {
        let pack = String(decoding: try fixture("homebrew"), as: UTF8.self)
        for file in ["", "{", "[]", "{}", pack] {
            #expect(await send("POST", "characters/import", file).status == 400)
        }
        #expect(await send("POST", "characters/other", "{}").status == 404)
        #expect(await CharacterStore(directory: directory.url).all().characters == [fighter])
    }

    @Test
    func survivesRestart() async throws {
        _ = try await change("hit-points", #"{"kind": "damage", "amount": 3}"#)
        let restarted = Router(version: "9.9.9", directory: directory.url)
        let response = await restarted.handle(Request(
            method: "GET",
            uri: "/api/characters/\(fighter.id)",
            headers: ["host": "localhost"],
        ))
        #expect(String(decoding: response.body, as: UTF8.self).contains(#""current":11"#))
    }

    @Test
    func addsEquipmentTogether() async throws {
        let body = #"{"items": [{"item": "srd:weapon/dagger", "quantity": 2}], "copper": 1234,"#
            + #" "source": "srd:class/fighter"}"#
        let coins = #"{"platinum": 1, "gold": 20, "electrum": 3, "silver": 40, "copper": 50}"#
        let before = try await change("profile", #"{"coins": \#(coins)}"#)
        #expect(before["coins"] as? [String: Int]
            == ["platinum": 1, "gold": 20, "electrum": 3, "silver": 40, "copper": 50])
        let sheet = try await change("add-equipment", body)
        let file = await send("GET", "characters/\(fighter.id)/file")
        let character = try JSONDecoder().decode(PlayerCharacter.self, from: file.body)
        #expect(character.takenEquipment == [EntryID(trusted: "srd:class/fighter")])
        // Coins stay as they are, however many there are.
        #expect(sheet["coins"] as? [String: Int]
            == ["platinum": 1, "gold": 32, "electrum": 3, "silver": 43, "copper": 54])
        #expect((sheet["inventory"] as? [Any])?.count
            == ((before["inventory"] as? [Any])?.count ?? 0) + 1)
        let partly = #"{"items": [{"item": "srd:weapon/dagger", "quantity": 1},"#
            + #" {"item": "nope", "quantity": 1}], "copper": 5}"#
        #expect(await rejects("add-equipment", partly))
    }

    @Test
    func keepsGrantsThatReferToDeletedContent() async throws {
        let id = UUID().uuidString
        let feat = #"{"id": "\#(id)", "name": "Lucky", "text": "", "#
            + #" "details": {"kind": "classFeature"}, "grants": []}"#
        #expect(await send("POST", "entries", #"{"entries": [\#(feat)]}"#).status == 200)
        let grant = #"{"type": "entry", "entry": "\#(id)"}"#
        _ = try await change("grants", #"{"grants": [\#(grant)]}"#)
        #expect(await send("DELETE", "entries/\(id)").status == 200)
        let language = #"{"type": "proficiency", "proficiency": "language.elvish"}"#
        _ = try await change("grants", #"{"grants": [\#(grant), \#(language)]}"#)
        #expect(await rejects("grants", #"{"grants": [{"type": "entry", "entry": "other"}]}"#))
    }

    @Test
    func gearWithBenefitsCanBeEquipped() async throws {
        for (item, canEquip) in [("goggles-of-night", true), ("potion-of-healing", false)] {
            let sheet = try await change("add-item", #"{"item": "srd:magic-item/\#(item)", "quantity": 1}"#)
            let added = (sheet["inventory"] as? [[String: Any]])?.last
            #expect(added?["canEquip"] as? Bool == canEquip)
        }
    }
}
