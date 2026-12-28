import Foundation
import Testing
@testable import FireballCore

/// A throwaway directory, removed when the value goes away.
final class TemporaryDirectory {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("fireball-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }

    func write(_ data: Data, path: String) throws {
        let file = url.appendingPathComponent(path)
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(),
            withIntermediateDirectories: true,
        )
        try data.write(to: file)
    }
}

func fixture(_ name: String) throws -> Data {
    let url = try #require(
        Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"),
    )
    return try Data(contentsOf: url)
}

struct ContentStoreTests {
    private let longsword: EntryID
    private let glaive: EntryID

    init() throws {
        longsword = try EntryID(string: "srd:weapon/longsword")
        glaive = try EntryID(string: "0b9f2c52-5a0e-4f43-8d6b-6f1d0c5b1a04")
    }

    @Test
    func loadsOnlySRDByDefault() async throws {
        let content = await ContentStore(directory: try TemporaryDirectory().url).content()
        #expect(content.packs.map { $0.id } == ["srd"])
        #expect(content.problems.isEmpty)
        #expect(content.entries[longsword] != nil)
    }

    @Test
    func loadsHomebrewAndSkipsInvalidPacks() async throws {
        let directory = try TemporaryDirectory()
        try directory.write(fixture("homebrew"), path: "packs/homebrew/tides.json")
        try directory.write(Data("{".utf8), path: "packs/homebrew/broken.json")
        try directory.write(Data("ignored".utf8), path: "packs/homebrew/notes.txt")
        // Reuses the SRD's IDs, so it can't replace SRD entries.
        let impostor = String(decoding: try fixture("srd-sample"), as: UTF8.self)
            .replacingOccurrences(of: #""id": "srd","#, with: #""id": "impostor","#)
        try directory.write(Data(impostor.utf8), path: "packs/homebrew/impostor.json")

        let content = await ContentStore(directory: directory.url).content()
        #expect(content.packs.map { $0.name } == [ContentStore.srd.name, "Tides and Coral"])
        #expect(content.entries[glaive]?.name == "Coral Glaive")
        #expect(content.problems.map { $0.source } == ["broken.json", "SRD sample"])
    }

    @Test
    func packsCanReferToEachOther() throws {
        func pack(id: String, grants: String) throws -> Pack {
            let json = """
            {"schemaVersion": 1, "id": "\(id)", "name": "\(id)", "entries": [{
              "id": "\(id)/feat", "name": "Feat", "text": "", "details": {"kind": "feat"},
              "grants": [{"type": "entry", "entry": "\(grants)"}]}]}
            """
            return try StrictJSON.read(Pack.self, data: Data(json.utf8))
        }
        let a = try pack(id: "a", grants: "b/feat")
        let b = try pack(id: "b", grants: "srd:feature/defense")
        #expect(Content(srd: ContentStore.srd, homebrew: [a, b]).packs.count == 3)
        // Without b, a is invalid. A pack that depends on a then is too.
        let c = try pack(id: "c", grants: "a/feat")
        let content = Content(srd: ContentStore.srd, homebrew: [c, a])
        #expect(content.packs.count == 1)
        #expect(Set(content.problems.map { $0.source }) == ["a", "c"])
        // The first of two packs with the same ID is kept.
        #expect(Content(srd: ContentStore.srd, homebrew: [b, b]).packs.count == 2)
    }
}
