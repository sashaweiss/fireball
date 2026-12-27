import Foundation

/// Logging, as timestamped lines on stderr and in `file`.
public enum Logger {
    /// Whether debug lines are shown on stderr. Set once, before the server
    /// starts.
    public nonisolated(unsafe) static var verbose = false

    /// Gets every line, including debug ones. Set once, before the server
    /// starts.
    nonisolated(unsafe) static var file: LogFile?

    public static func debug(_ message: String) {
        write("", message, isShown: verbose)
    }

    public static func warn(_ message: String) {
        write("warning: ", message, isShown: true)
    }

    public static func error(_ message: String) {
        write("error: ", message, isShown: true)
    }

    private static func write(_ prefix: String, _ message: String, isShown: Bool) {
        guard isShown || file != nil else { return }
        let time = Date().formatted(
            Date.ISO8601FormatStyle(includingFractionalSeconds: true, timeZone: .current),
        )
        let line = "\(time) fireball: \(prefix)\(message)\n"
        if isShown {
            FileHandle.standardError.write(Data(line.utf8))
        }
        file?.write(line)
    }
}
