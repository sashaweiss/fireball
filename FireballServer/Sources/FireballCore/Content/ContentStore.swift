import Foundation

/// Loads the bundled SRD, homebrew from `packs/`, and changes to the SRD from
/// `edits/`.
actor ContentStore {
    static let srd: Pack = {
        do {
            return try Pack.read(data: Data(PackageResources.srd_json))
        } catch {
            fatalError("the bundled SRD is invalid: \(error)")
        }
    }()

    /// Tells whether a file has changed.
    private struct FileState: Equatable {
        let modified: Date?
        let size: Int?
    }

    private struct Snapshot {
        let files: [URL: FileState]
        let content: Content
    }

    private let directory: URL
    private var snapshot: Snapshot?

    init(directory: URL) {
        self.directory = directory
    }

    private var packsDirectory: URL { directory.appendingPathComponent("packs") }
    private var editsDirectory: URL { directory.appendingPathComponent("edits") }

    /// The current content. Reads the files again if any have changed.
    func content() -> Content {
        let packFiles = files(directory: packsDirectory)
        let editFiles = files(directory: editsDirectory)
        let files = packFiles.merging(editFiles) { first, _ in first }
        if let snapshot, snapshot.files == files { return snapshot.content }

        var problems: [ContentProblem] = []
        var isComplete = true
        func read<T: VersionedFile>(_ type: T.Type, files: [URL: FileState]) -> [T] {
            files.keys.sorted { $0.path < $1.path }.compactMap { file in
                do {
                    return try StrictJSON.read(type, data: Data(contentsOf: file))
                } catch {
                    let issues = (error as? ContentError)?.issues
                    // It might be readable next time, without having changed.
                    if issues == nil { isComplete = false }
                    problems.append(ContentProblem(
                        source: file.lastPathComponent,
                        issues: issues ?? [ContentIssue(path: "", message: "\(error)")],
                    ))
                    return nil
                }
            }
        }
        let homebrew = read(Pack.self, files: packFiles)
        let edits = read(ContentEdit.self, files: editFiles)
        let content = Content(
            srd: Self.srd,
            homebrew: homebrew,
            edits: edits,
            problems: problems,
        )
        for problem in content.problems {
            for issue in problem.issues { Logger.warn("\(problem.source): \(issue)") }
        }
        snapshot = isComplete ? Snapshot(files: files, content: content) : nil
        return content
    }

    private func files(directory: URL) -> [URL: FileState] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
        )) ?? []
        let states = files.filter { $0.pathExtension == "json" }.map { file in
            let attributes = try? FileManager.default
                .attributesOfItem(atPath: file.resolvingSymlinksInPath().path)
            return (file, FileState(
                modified: attributes?[.modificationDate] as? Date,
                size: attributes?[.size] as? Int,
            ))
        }
        return Dictionary(uniqueKeysWithValues: states)
    }
}
