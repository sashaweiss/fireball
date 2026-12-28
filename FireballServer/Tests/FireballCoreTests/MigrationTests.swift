import Foundation
import Testing
@testable import FireballCore

struct MigrationTests {
    private let directory: TemporaryDirectory
    private let migration: Migration

    init() throws {
        directory = try TemporaryDirectory()
        migration = Migration(directory: directory.url)
    }

    /// Every file, by path, with what's in it.
    private func files() throws -> [String: String] {
        let paths = try FileManager.default.subpathsOfDirectory(atPath: directory.url.path)
        return Dictionary(uniqueKeysWithValues: paths.compactMap { path in
            let file = directory.url.appendingPathComponent(path)
            guard let data = try? Data(contentsOf: file) else { return nil }
            let name = path.replacingOccurrences(of: "\\", with: "/")
            return (name, String(decoding: data, as: UTF8.self))
        })
    }

    private func write(_ paths: String...) throws {
        for path in paths { try directory.write(Data("from \(path)".utf8), path: path) }
    }

    private func exists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: directory.url.appendingPathComponent(path).path)
    }

    private let migrated = [
        "packs/homebrew/homebrew.json": "from packs/homebrew.json",
        "packs/homebrew/tides.json": "from packs/tides.json",
        "packs/phb.json": "from books/phb.json",
        "settings.json": "from settings.json",
    ]

    /// The files don't have to be readable.
    @Test
    func movesOldFolders() throws {
        try write("packs/homebrew.json", "packs/tides.json", "books/phb.json", "settings.json")
        #expect(migration.isNeeded)
        try migration.run()
        #expect(try files() == migrated)
        #expect(!exists("books") && !exists("packs-moving"))

        #expect(!migration.isNeeded)
        try migration.run()
        #expect(try files() == migrated)
    }

    @Test(arguments: [false, true])
    func finishesWhatWasInterrupted(hasNewFolder: Bool) throws {
        try write("packs/homebrew.json", "packs/tides.json", "books/phb.json", "settings.json")
        try FileManager.default.moveItem(
            at: directory.url.appendingPathComponent("packs"),
            to: directory.url.appendingPathComponent("packs-moving"),
        )
        if hasNewFolder {
            try FileManager.default.createDirectory(
                at: directory.url.appendingPathComponent("packs"),
                withIntermediateDirectories: false,
            )
        }
        #expect(migration.isNeeded)
        try migration.run()
        #expect(try files() == migrated)
        #expect(!migration.isNeeded)
    }

    /// Otherwise, the first book imported would look like old homebrew.
    @Test
    func leavesNewFoldersAlone() throws {
        #expect(migration.isNeeded)
        try migration.run()
        #expect(exists("packs/homebrew"))
        try write("packs/phb.json")
        #expect(!migration.isNeeded)
        try migration.run()
        #expect(try files() == ["packs/phb.json": "from packs/phb.json"])
    }

    @Test
    func neverReplacesABook() throws {
        try write("packs/homebrew/tides.json", "packs/phb.json", "books/phb.json", "books/xge.json")
        try migration.run()
        #expect(try files() == [
            "packs/homebrew/tides.json": "from packs/homebrew/tides.json",
            "packs/phb.json": "from packs/phb.json",
            "packs/xge.json": "from books/xge.json",
            "books/phb.json": "from books/phb.json",
        ])
        #expect(!migration.isNeeded)
    }

#if !os(Windows)
    @Test
    func leavesLinkedBooksAlone() throws {
        try write("packs/tides.json", "elsewhere/phb.json")
        try FileManager.default.createSymbolicLink(
            at: directory.url.appendingPathComponent("books"),
            withDestinationURL: directory.url.appendingPathComponent("elsewhere"),
        )
        try migration.run()
        #expect(exists("elsewhere/phb.json") && exists("books/phb.json"))
        #expect(exists("packs/homebrew/tides.json"))
        #expect(!migration.isNeeded)
    }
#endif
}
