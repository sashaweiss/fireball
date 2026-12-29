import Foundation
import Testing
@testable import FireballCore

func exampleFighterData() throws -> Data {
    try Data(contentsOf: URL(fileURLWithPath: #filePath)
        .appendingPathComponent("../../../../examples/fighter.json").standardizedFileURL)
}

func exampleFighter() throws -> PlayerCharacter {
    try StrictJSON.read(PlayerCharacter.self, data: exampleFighterData())
}

struct CharacterStoreTests {
    @Test
    func roundTripsExample() throws {
        let data = try exampleFighterData()
        let written = try StrictJSON.write(exampleFighter())
        #expect(String(decoding: written, as: UTF8.self) == String(decoding: data, as: UTF8.self))
    }

    @Test
    func addsUpdatesAndDeletes() async throws {
        let store = CharacterStore(directory: try TemporaryDirectory().url)
        let fighter = try exampleFighter()
        #expect(await store.all().characters.isEmpty)
        try await store.add(fighter)
        await #expect(throws: CharacterError.alreadyExists) { try await store.add(fighter) }
        #expect(await store.all().characters == [fighter])

        let updated = try await store.update(id: fighter.id) { $0.damageTaken = 4 }
        #expect(updated.damageTaken == 4)
        #expect(try await store.character(id: fighter.id) == updated)
        await #expect(throws: ParseError.self) {
            try await store.update(id: fighter.id) {
                $0.damageTaken = 9
                throw ParseError("rejected")
            }
        }
        #expect(try await store.character(id: fighter.id) == updated)

        try await store.delete(id: fighter.id)
        await #expect(throws: CharacterError.notFound) {
            try await store.character(id: fighter.id)
        }
    }

    // MARK: - File names

    private func names(_ directory: TemporaryDirectory) throws -> [String] {
        try FileManager.default
            .contentsOfDirectory(atPath: directory.url.appendingPathComponent("characters").path)
            .sorted()
    }

    private func setAge(_ seconds: Double, path: String, in directory: TemporaryDirectory) throws {
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: -seconds)],
            ofItemAtPath: directory.url.appendingPathComponent(path).path,
        )
    }

    @Test
    func namesFilesAfterCharacters() async throws {
        let directory = try TemporaryDirectory()
        let store = CharacterStore(directory: directory.url)
        let character = PlayerCharacter(name: "Thia Brightwood")
        let id = character.id.uuidString.lowercased()
        try await store.add(character)
        #expect(try names(directory) == ["Thia Brightwood-\(id).json"])
        for (name, file) in [
            ("Þóra / Ærinn", "Þóra Ærinn"),
            ("🐉", "Character"),
            ("Bo", "Bo"),
            (String(repeating: "龍", count: 5000), String(repeating: "龍", count: 26)),
        ] {
            let renamed = try await store.update(id: character.id) { $0.name = name }
            #expect(renamed.name == name)
            #expect(try names(directory) == ["\(file)-\(id).json"])
            #expect(await store.all().characters == [renamed])
        }
        // Whether or not the disk ignores case.
        let renamed = try await store.update(id: character.id) { $0.name = "BO" }
        #expect(try names(directory) == ["BO-\(id).json"])
        #expect(await store.all().characters == [renamed])
        try await store.delete(id: character.id)
        #expect(try names(directory).isEmpty)
    }

    @Test
    func renamesOldFilesWhenSaved() async throws {
        let directory = try TemporaryDirectory()
        let store = CharacterStore(directory: directory.url)
        let fighter = try exampleFighter()
        let id = fighter.id.uuidString.lowercased()
        try directory.write(exampleFighterData(), path: "characters/\(id).json")
        #expect(await store.all().characters == [fighter])
        #expect(try await store.character(id: fighter.id) == fighter)
        await #expect(throws: CharacterError.alreadyExists) { try await store.add(fighter) }
        #expect(try names(directory) == ["\(id).json"])
        let updated = try await store.update(id: fighter.id) { $0.damageTaken = 2 }
        #expect(try names(directory) == ["\(fighter.fileName)-\(id).json"])
        #expect(await store.all().characters == [updated])
    }

    @Test
    func usesTheNewestCopyAndKeepsTheRest() async throws {
        let directory = try TemporaryDirectory()
        let store = CharacterStore(directory: directory.url)
        var character = PlayerCharacter(name: "New")
        let id = character.id.uuidString.lowercased()
        let copy = try StrictJSON.write(character)
        // Has the name that the other one should get.
        try directory.write(copy, path: "characters/New-\(id).json")
        try setAge(60, path: "characters/New-\(id).json", in: directory)
        character.damageTaken = 3
        try directory.write(StrictJSON.write(character), path: "characters/Old-\(id).json")
        try setAge(30, path: "characters/Old-\(id).json", in: directory)
        // Can't be read, and doesn't hide the others.
        try directory.write(Data("{".utf8), path: "characters/Broken-\(id).json")
        try directory.write(copy, path: "characters/New.json")
        #expect(await store.all().characters == [character])

        let updated = try await store.update(id: character.id) { $0.damageTaken = 4 }
        #expect(await store.all().characters == [updated])
        #expect(try names(directory) == [
            "Broken-\(id).json",
            "New-\(id).json",
            "New.json",
            "Old-\(id).json",
        ])
        let kept = directory.url.appendingPathComponent("characters/New-\(id).json")
        #expect(try Data(contentsOf: kept) == copy)
    }

    @Test(arguments: [
        ("Thia Brightwood", "Thia Brightwood"),
        ("Dr. O'Brien, Jr.", "Dr. O'Brien, Jr"),
        (#"a<b>c:d"e/f\g|h?i*j"#, "a b c d e f g h i j"),
        ("../../etc", "etc"),
        ("  ", "Character"),
        ("a\nb\u{0}c", "a b c"),
        ("...", "Character"),
        ("con", "_con"),
        ("Aux.b", "_Aux.b"),
        ("COM1", "_COM1"),
        ("Connie", "Connie"),
        ("José", "José"),
        ("Bo 🐉", "Bo"),
        (String(repeating: "a", count: 79) + " b", String(repeating: "a", count: 79)),
    ])
    func makesSafeFileNames(name: String, expected: String) {
        #expect(PlayerCharacter(name: name).fileName == expected)
    }

    @Test
    func leavesUnknownVersionsAlone() async throws {
        let directory = try TemporaryDirectory()
        let store = CharacterStore(directory: directory.url)
        let fighter = try exampleFighter()
        let path = "characters/\(fighter.id.uuidString.lowercased()).json"
        let current = #""schemaVersion" : \#(Schema.currentVersion)"#
        let data = Data(String(decoding: try exampleFighterData(), as: UTF8.self)
            .replacingOccurrences(of: current, with: #""schemaVersion" : 999"#).utf8)
        try directory.write(data, path: path)
        await #expect(throws: NewerVersionError.self) {
            try await store.update(id: fighter.id) { $0.damageTaken = 1 }
        }
        #expect(await store.all().characters.isEmpty)
        #expect(try Data(contentsOf: directory.url.appendingPathComponent(path)) == data)
    }
}
