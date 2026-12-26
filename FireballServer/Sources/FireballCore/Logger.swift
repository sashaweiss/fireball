import Foundation

/// Logging, as timestamped lines on stderr.
public enum Logger {
    /// Whether debug lines are shown. Set once, before the server starts.
    public nonisolated(unsafe) static var verbose = false

    public static func debug(_ message: String) {
        if verbose {
            write("", message)
        }
    }

    public static func warn(_ message: String) {
        write("warning: ", message)
    }

    public static func error(_ message: String) {
        write("error: ", message)
    }

    private static func write(_ prefix: String, _ message: String) {
        let time = Date().formatted(
            Date.ISO8601FormatStyle(includingFractionalSeconds: true, timeZone: .current)
                .time(includingFractionalSeconds: true),
        )
        FileHandle.standardError.write(Data("\(time) fireball: \(prefix)\(message)\n".utf8))
    }
}
