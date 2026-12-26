import Foundation
import Testing
@testable import FireballCore

/// Checks the other books in `content/`, which aren't in the repo, if they're
/// there.
struct ContentDirectoryTests {
    @Test
    func booksAreValid() throws {
        let directory = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("content")
        let files = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
        )
        let books = try files
            .filter { $0.pathExtension == "json" && $0.lastPathComponent != "srd.json" }
            .map { try StrictJSON.read(Pack.self, data: Data(contentsOf: $0)) }
        let content = Content(srd: ContentStore.srd, books: books)
        for problem in content.problems {
            Issue.record("\(problem.source): \(problem.issues.map { "\($0.path): \($0.message)" })")
        }
        #expect(content.packs.count == books.count + 1)
    }
}
