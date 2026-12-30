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

/// Keeps each character in its own file, `characters/<name>-<id>.json`. Only the
/// ID matters for finding it. Older files are named `<id>.json`.
actor CharacterStore {
    private let userFiles: UserFiles
    private let directory: URL
    private let images: CharacterImages

    init(directory: URL) {
        userFiles = UserFiles(directory: directory)
        self.directory = directory.appendingPathComponent("characters")
        images = CharacterImages(directory: self.directory.appendingPathComponent("images"))
    }

    /// All readable characters, by name, and what's wrong with the rest.
    func all() -> (characters: [PlayerCharacter], problems: [ContentProblem]) {
        var problems: [ContentProblem] = []
        let characters = Dictionary(grouping: files()) { id(file: $0) }
            .compactMap { id, files -> PlayerCharacter? in
                guard let id else {
                    for file in files {
                        Logger.warn("\(file.lastPathComponent): the name doesn't end with an ID")
                    }
                    return nil
                }
                do {
                    return try newest(id: id, files: files).character
                } catch {
                    problems.append(ContentProblem(
                        source: files.map { $0.lastPathComponent }.joined(separator: ", "),
                        issues: (error as? ContentError)?.issues
                            ?? [ContentIssue(path: "", message: Self.message(error: error))],
                    ))
                    return nil
                }
            }
            .sorted { ($0.name, $0.id.uuidString) < ($1.name, $1.id.uuidString) }
        return (characters, problems.sorted { $0.source < $1.source })
    }

    private static func message(error: any Error) -> String {
        error is CocoaError ? error.localizedDescription : "\(error)"
    }

    func character(id: UUID) throws -> PlayerCharacter {
        try newest(id: id).character
    }

    /// Returns it as saved, with its images in files.
    @discardableResult
    func add(_ character: PlayerCharacter) throws -> PlayerCharacter {
        guard files(id: character.id).isEmpty else { throw CharacterError.alreadyExists }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("\(character.id.uuidString.lowercased()).json")
        var character = character
        try saveImages(character: &character)
        try write(character, file: file)
        return character
    }

    /// Changes a character. Nothing is saved if `change` throws.
    func update(
        id: UUID,
        change: @Sendable (inout PlayerCharacter) throws -> Void,
    ) throws -> PlayerCharacter {
        var (file, character) = try newest(id: id)
        let images = character.appearance?.images ?? []
        try change(&character)
        try saveImages(character: &character)
        try write(character, file: file)
        removeUnused(images: images)
        return character
    }

    func delete(id: UUID) throws {
        let (file, character) = try newest(id: id)
        try FileManager.default.removeItem(at: file)
        removeUnused(images: character.appearance?.images ?? [])
    }

    /// With its images in it, so that the file is all there is to share.
    func exported(id: UUID) throws -> PlayerCharacter {
        var character = try character(id: id)
        let portrait = character.appearance?.portrait.flatMap { images.dataURL(name: $0) }
        let background = character.appearance?.background.flatMap { images.dataURL(name: $0) }
        character.appearance?.portrait = portrait
        character.appearance?.background = background
        return character
    }

    func image(name: String) -> (data: Data, contentType: String)? {
        images.read(name: name)
    }

    // MARK: - Images

    /// Puts images that came as `data:` URLs into files.
    private func saveImages(character: inout PlayerCharacter) throws {
        if let portrait = character.appearance?.portrait, portrait.hasPrefix("data:") {
            character.appearance?.portrait = try images.save(dataURL: portrait)
        }
        if let background = character.appearance?.background, background.hasPrefix("data:") {
            character.appearance?.background = try images.save(dataURL: background)
        }
    }

    /// Removes those that no character's file mentions, including copies and
    /// files that can't be read.
    private func removeUnused(images names: [String]) {
        let texts = files().compactMap { try? String(contentsOf: $0, encoding: .utf8) }
        for name in names where !texts.contains(where: { $0.contains(name) }) {
            images.remove(name: name)
        }
    }

    // MARK: - Files

    private func files() -> [URL] {
        let files = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: .skipsHiddenFiles,
        )
        // Built from `directory`, for `UserFiles` to tell where they are in it.
        return (files ?? []).filter { $0.pathExtension == "json" }
            .map { directory.appendingPathComponent($0.lastPathComponent) }
    }

    private func files(id: UUID) -> [URL] {
        files().filter { self.id(file: $0) == id }
    }

    /// The ID that a file's name ends with.
    private func id(file: URL) -> UUID? {
        UUID(uuidString: String(file.deletingPathExtension().lastPathComponent.suffix(36)))
    }

    private func newest(id: UUID) throws -> (file: URL, character: PlayerCharacter) {
        try newest(id: id, files: files(id: id))
    }

    /// The last saved of the files that have an ID, since someone might have
    /// made copies. Skips those that can't be read, unless none can.
    private func newest(
        id: UUID,
        files: [URL],
    ) throws -> (file: URL, character: PlayerCharacter) {
        let dated = files.map { file in
            let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
            return (file: file, date: attributes?[.modificationDate] as? Date ?? .distantPast)
        }
        let sorted = dated.sorted {
            ($1.date, $0.file.lastPathComponent) < ($0.date, $1.file.lastPathComponent)
        }
        var problem: any Error = CharacterError.notFound
        for (file, _) in sorted {
            do {
                let character = try PlayerCharacter.read(data: Data(contentsOf: file))
                // Otherwise, a copied file's changes would go to the original.
                guard character.id == id else {
                    throw ParseError("the ID inside doesn't match the file's name")
                }
                return (file, character)
            } catch let error as NewerVersionError {
                // An older copy would be missing what was saved since.
                throw error
            } catch {
                Logger.warn("\(file.lastPathComponent): \(error)")
                problem = error
            }
        }
        throw problem
    }

    /// Saves to `file`, then renames it if the character's name changed. If it
    /// can't be renamed, such as when there's a copy with that name, it's still
    /// saved, and found by its ID.
    private func write(_ character: PlayerCharacter, file: URL) throws {
        try userFiles.write(StrictJSON.write(character), file: file)
        let name = "\(character.fileName)-\(character.id.uuidString.lowercased()).json"
        guard file.lastPathComponent != name else { return }
        let renamed = file.deletingLastPathComponent().appendingPathComponent(name)
        do {
            try FileManager.default.moveItem(at: file, to: renamed)
        } catch {
            Logger.debug("cannot rename \(file.lastPathComponent): \(error)")
        }
    }
}
