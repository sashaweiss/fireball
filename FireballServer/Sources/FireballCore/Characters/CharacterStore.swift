import Foundation

enum CharacterError: Error, CustomStringConvertible {
    case notFound
    case alreadyExists

    var description: String {
        switch self {
        case .notFound: "no such character"
        case .alreadyExists: "a character with this ID already exists"
        }
    }
}

/// Keeps each character in its own file, `characters/<id>.json`.
actor CharacterStore {
    private let directory: URL

    init(directory: URL) {
        self.directory = directory.appendingPathComponent("characters")
    }

    private func file(id: UUID) -> URL {
        directory.appendingPathComponent("\(id.uuidString.lowercased()).json")
    }

    /// All readable characters, by name. Logs and skips the rest.
    func all() -> [PlayerCharacter] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
        )) ?? []
        return files.filter { $0.pathExtension == "json" }
            .compactMap { file in
                do {
                    return try read(file: file)
                } catch {
                    Logger.warn("\(file.lastPathComponent): \(error)")
                    return nil
                }
            }
            .sorted { ($0.name, $0.id.uuidString) < ($1.name, $1.id.uuidString) }
    }

    func character(id: UUID) throws -> PlayerCharacter {
        let file = file(id: id)
        guard FileManager.default.fileExists(atPath: file.path) else {
            throw CharacterError.notFound
        }
        return try read(file: file)
    }

    func add(_ character: PlayerCharacter) throws {
        guard !FileManager.default.fileExists(atPath: file(id: character.id).path) else {
            throw CharacterError.alreadyExists
        }
        try write(character)
    }

    /// Changes a character. Nothing is saved if `change` throws.
    func update(
        id: UUID,
        change: @Sendable (inout PlayerCharacter) throws -> Void,
    ) throws -> PlayerCharacter {
        var character = try character(id: id)
        try change(&character)
        try write(character)
        return character
    }

    func delete(id: UUID) throws {
        _ = try character(id: id)
        try FileManager.default.removeItem(at: file(id: id))
    }

    private func read(file: URL) throws -> PlayerCharacter {
        let character = try PlayerCharacter.read(data: Data(contentsOf: file))
        // Otherwise, a copied file's changes would go to the original.
        guard file.lastPathComponent == self.file(id: character.id).lastPathComponent else {
            throw ParseError("the ID inside doesn't match the file's name")
        }
        return character
    }

    private func write(_ character: PlayerCharacter) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try StrictJSON.write(character).write(to: file(id: character.id), options: .atomic)
    }
}
