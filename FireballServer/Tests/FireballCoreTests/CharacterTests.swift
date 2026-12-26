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
        #expect(await store.all().isEmpty)
        try await store.add(fighter)
        await #expect(throws: CharacterError.alreadyExists) { try await store.add(fighter) }
        #expect(await store.all() == [fighter])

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

    @Test
    func leavesUnknownVersionsAlone() async throws {
        let directory = try TemporaryDirectory()
        let store = CharacterStore(directory: directory.url)
        let fighter = try exampleFighter()
        let path = "characters/\(fighter.id.uuidString.lowercased()).json"
        let data = Data(String(decoding: try exampleFighterData(), as: UTF8.self)
            .replacingOccurrences(of: #""schemaVersion" : 1"#, with: #""schemaVersion" : 2"#).utf8)
        try directory.write(data, path: path)
        await #expect(throws: ContentError.self) {
            try await store.update(id: fighter.id) { $0.damageTaken = 1 }
        }
        #expect(await store.all().isEmpty)
        #expect(try Data(contentsOf: directory.url.appendingPathComponent(path)) == data)
    }
}
