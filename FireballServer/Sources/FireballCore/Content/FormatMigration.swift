import Foundation

/// Updates the player's files to the current `Schema` version. If it's
/// interrupted, the files left are still old, so running it again finishes it.
struct FormatMigration: MigrationStep {
    private let directory: URL
    private let notice: UpdateNotice

    init(directory: URL) {
        self.directory = directory
        notice = UpdateNotice(directory: directory)
    }

    var isNeeded: Bool {
        (packs + characters + [settings]).contains { UserFiles.isOld(file: $0) }
    }

    /// Leaves files that it can't update. What reads them says what's wrong.
    func run() {
        for file in packs {
            update(file: file) { (pack: Pack) in
                // The bundled SRD is used instead of one that's here.
                pack.id == ContentStore.srd.id ? nil : pack.name
            }
        }
        for file in characters {
            update(file: file) { (_: PlayerCharacter) in nil }
        }
        update(file: settings) { (_: Settings) in nil }
    }

    private var packs: [URL] { files(folder: "packs") + files(folder: "packs/homebrew") }

    private var characters: [URL] { files(folder: "characters") }

    private var settings: URL { directory.appendingPathComponent("settings.json") }

    private func files(folder: String) -> [URL] {
        let folder = directory.appendingPathComponent(folder)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { $0.hasSuffix(".json") }.sorted()
            .map { folder.appendingPathComponent($0) }
    }

    /// `noticeName` is what to tell the player was updated, if its contents
    /// change.
    private func update<T: VersionedFile>(file: URL, noticeName: (T) -> String?) {
        guard UserFiles.isOld(file: file) else { return }
        do {
            guard let migrated = try Schema.migrate(data: Data(contentsOf: file)) else { return }
            let value = try StrictJSON.decode(T.self, data: migrated.data)
            let updatedPacks = notice.packs
            if migrated.hasNewContents, let name = noticeName(value) {
                // First, so that an interruption can't skip it.
                try notice.add(pack: name)
            }
            do {
                try UserFiles(directory: directory).update(file: file, data: migrated.data)
            } catch {
                try? notice.save(packs: updatedPacks)
                throw error
            }
            Logger.debug("updated the format of \(file.path)")
        } catch {
            Logger.error("cannot update the format of \(file.path): \(error)")
        }
    }
}

// MARK: -

/// The packs that have been updated since the player was last told about it.
struct UpdateNotice {
    private let file: URL

    init(directory: URL) {
        file = directory.appendingPathComponent("updated-packs.json")
    }

    /// Their names.
    var packs: [String] {
        (try? JSONDecoder().decode([String].self, from: Data(contentsOf: file))) ?? []
    }

    func add(pack: String) throws {
        if !packs.contains(pack) { try save(packs: packs + [pack]) }
    }

    func save(packs: [String]) throws {
        try StrictJSON.write(packs).write(to: file, options: .atomic)
    }

    /// Keeps any that were added since the player's page asked.
    func dismiss(packs shown: [String]) throws {
        let packs = packs
        let left = packs.filter { !shown.contains($0) }
        if left != packs { try save(packs: left) }
    }
}
