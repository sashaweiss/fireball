import Foundation

/// Writes packs, characters, and settings in the config directory.
struct UserFiles {
    let directory: URL

    /// Whether a file is in an older format, that this version can update.
    static func isOld(file: URL) -> Bool {
        guard let data = try? Data(contentsOf: file) else { return false }
        return Schema.isOld(data: data)
    }

    /// Replaces a file. If it's in an older format, keeps a copy of it first.
    func write(_ data: Data, file: URL) throws {
        if Self.isOld(file: file) { try keepOriginal(file: file) }
        // Writing to a link would replace it.
        try data.write(to: file.resolvingSymlinksInPath(), options: .atomic)
    }

    /// Like `write`, but keeps the file's date, which says which copy of a
    /// character is the latest.
    func update(file: URL, data: Data) throws {
        let target = file.resolvingSymlinksInPath().path
        let date = try FileManager.default.attributesOfItem(atPath: target)[.modificationDate]
        try write(data, file: file)
        if let date {
            try? FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: target)
        }
    }

    /// Copies a file to the same place in `backups/`, unless the same copy is
    /// already there.
    private func keepOriginal(file: URL) throws {
        let data = try Data(contentsOf: file)
        let path = file.pathComponents.dropFirst(directory.pathComponents.count)
        let folder = path.dropLast().reduce(directory.appendingPathComponent("backups")) {
            $0.appendingPathComponent($1)
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = file.deletingPathExtension().lastPathComponent
        for number in 1... {
            let suffix = number == 1 ? "" : "-\(number)"
            let copy = folder.appendingPathComponent("\(name)\(suffix).json")
            guard FileManager.default.fileExists(atPath: copy.path) else {
                try data.write(to: copy, options: .withoutOverwriting)
                return
            }
            if (try? Data(contentsOf: copy)) == data { return }
        }
    }
}
