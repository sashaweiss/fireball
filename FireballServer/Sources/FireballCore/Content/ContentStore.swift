import Foundation

/// Loads the bundled SRD, homebrew packs from `packs/`, and `edits.json`.
actor ContentStore {
    static let srd: Pack = {
        do {
            return try PackReader.read(data: Data(PackageResources.srd_json))
        } catch {
            fatalError("the bundled SRD is invalid: \(error)")
        }
    }()

    private struct Snapshot {
        let files: [URL: Date]
        let content: Content
    }

    private let directory: URL
    private var snapshot: Snapshot?

    init(directory: URL) {
        self.directory = directory
    }

    private var packsDirectory: URL { directory.appendingPathComponent("packs") }
    private var editsFile: URL { directory.appendingPathComponent("edits.json") }

    /// The current content. Reads the files again if any have changed.
    func content() -> Content {
        let files = currentFiles()
        if let snapshot, snapshot.files == files { return snapshot.content }

        var problems: [ContentProblem] = []
        var homebrew: [Pack] = []
        var edits: [ContentEdit] = []
        for file in files.keys.sorted(by: { $0.path < $1.path }) {
            do {
                let data = try Data(contentsOf: file)
                if file == editsFile {
                    edits = try PackReader.parse(ContentEdits.self, data: data).edits
                } else {
                    homebrew.append(try PackReader.parse(Pack.self, data: data))
                }
            } catch {
                let issues = (error as? ContentError)?.issues
                    ?? [ContentIssue(path: "", message: "\(error)")]
                problems.append(ContentProblem(source: file.lastPathComponent, issues: issues))
            }
        }
        let content = Content(
            srd: Self.srd,
            homebrew: homebrew,
            edits: edits,
            problems: problems,
        )
        for problem in content.problems {
            for issue in problem.issues { Logger.warn("\(problem.source): \(issue)") }
        }
        snapshot = Snapshot(files: files, content: content)
        return content
    }

    /// Modification dates of the files that exist.
    private func currentFiles() -> [URL: Date] {
        let packs = (try? FileManager.default.contentsOfDirectory(
            at: packsDirectory,
            includingPropertiesForKeys: nil,
        )) ?? []
        var files: [URL: Date] = [:]
        for file in packs.filter({ $0.pathExtension == "json" }) + [editsFile] {
            let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
            files[file] = attributes?[.modificationDate] as? Date
        }
        return files
    }
}
