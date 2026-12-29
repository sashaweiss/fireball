import Foundation

/// Updates what older versions saved. Runs at launch, before anything else uses
/// the directory. If it's interrupted, running it again finishes it.
struct Migration {
    private let steps: [any MigrationStep]

    init(directory: URL) {
        steps = [
            PackFolderMigration(directory: directory),
            FormatMigration(directory: directory),
        ]
    }

    var isNeeded: Bool { steps.contains { $0.isNeeded } }

    func run() throws {
        for step in steps where step.isNeeded { try step.run() }
    }
}

protocol MigrationStep {
    var isNeeded: Bool { get }
    /// Can run again after it's interrupted. Throws only if Fireball can't start
    /// without it.
    func run() throws
}

// MARK: -

/// Moves packs from where older versions kept them.
struct PackFolderMigration: MigrationStep {
    private let books: URL
    private let packs: URL
    private let homebrew: URL
    /// Where homebrew is while it's between folders.
    private let moving: URL

    init(directory: URL) {
        books = directory.appendingPathComponent("books")
        packs = directory.appendingPathComponent("packs")
        homebrew = packs.appendingPathComponent("homebrew")
        moving = directory.appendingPathComponent("packs-moving")
    }

    var isNeeded: Bool { !exists(homebrew) || !oldBooks.isEmpty }

    /// Through 0.5.2, homebrew was in `packs/`, and other books in `books/`.
    /// Having `packs/homebrew/` is what shows that homebrew has moved.
    func run() throws {
        let files = FileManager.default
        if !exists(homebrew) {
            if exists(packs), !exists(moving) { try files.moveItem(at: packs, to: moving) }
            if exists(moving) {
                try files.createDirectory(at: packs, withIntermediateDirectories: true)
                try files.moveItem(at: moving, to: homebrew)
            } else {
                try files.createDirectory(at: homebrew, withIntermediateDirectories: true)
            }
        }
        for name in oldBooks {
            try files.moveItem(
                at: books.appendingPathComponent(name),
                to: packs.appendingPathComponent(name),
            )
        }
        if exists(books), !isLink(books) {
            let isEmpty = try files.contentsOfDirectory(atPath: books.path).isEmpty
            if isEmpty { try files.removeItem(at: books) }
        }
        Logger.debug("moved packs to where this version keeps them")
    }

    /// Those that aren't in `packs/` too. A link's files belong to something
    /// else, so they stay there.
    private var oldBooks: [String] {
        guard !isLink(books) else { return [] }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: books.path)) ?? []
        return names.filter {
            $0.hasSuffix(".json") && !exists(packs.appendingPathComponent($0))
        }
    }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    private func isLink(_ url: URL) -> Bool {
        (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil
    }
}
