import Foundation

/// A file of log lines, added to on each run.
final class LogFile: @unchecked Sendable {
    private let handle: FileHandle
    private let lock = NSLock()

    /// Opens `file`, creating it if needed. If it's larger than `maximumSize`,
    /// first moves it to `<file>.old`, replacing any already there.
    init(file: URL, maximumSize: Int = 5 * 1024 * 1024) throws {
        let files = FileManager.default
        try files.createDirectory(
            at: file.deletingLastPathComponent(),
            withIntermediateDirectories: true,
        )
        let size = try? files.attributesOfItem(atPath: file.path)[.size] as? Int
        if let size, size > maximumSize {
            let old = file.appendingPathExtension("old")
            try? files.removeItem(at: old)
            try files.moveItem(at: file, to: old)
        }
        if !files.fileExists(atPath: file.path) {
            try Data().write(to: file)
        }
        handle = try FileHandle(forWritingTo: file)
    }

    func write(_ line: String) {
        lock.withLock {
            // There's nowhere to report a failure to log. Another process may
            // have added to the file, so find its end each time.
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(line.utf8))
        }
    }
}
