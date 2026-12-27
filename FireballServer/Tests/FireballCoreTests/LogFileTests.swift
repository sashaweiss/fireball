import Foundation
import Testing
@testable import FireballCore

struct LogFileTests {
    @Test
    func addsToTheFileUntilItsTooLarge() throws {
        let directory = try TemporaryDirectory()
        let file = directory.url.appendingPathComponent("logs/fireball.log")
        let old = directory.url.appendingPathComponent("logs/fireball.log.old")

        try LogFile(file: file, maximumSize: 8).write("one\n")
        try LogFile(file: file, maximumSize: 8).write("two, too large\n")
        #expect(try String(contentsOf: file, encoding: .utf8) == "one\ntwo, too large\n")
        #expect(!FileManager.default.fileExists(atPath: old.path))

        try LogFile(file: file, maximumSize: 8).write("three\n")
        #expect(try String(contentsOf: file, encoding: .utf8) == "three\n")
        #expect(try String(contentsOf: old, encoding: .utf8) == "one\ntwo, too large\n")
    }

    @Test
    func sharesTheFile() throws {
        let directory = try TemporaryDirectory()
        let file = directory.url.appendingPathComponent("fireball.log")
        let first = try LogFile(file: file)
        let second = try LogFile(file: file)
        first.write("one\n")
        second.write("two\n")
        first.write("three\n")
        #expect(try String(contentsOf: file, encoding: .utf8) == "one\ntwo\nthree\n")
    }
}
