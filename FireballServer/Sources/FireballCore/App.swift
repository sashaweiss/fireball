import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if os(Windows)
import WinSDK
#endif

public struct ExitError: Error, CustomStringConvertible {
    public let description: String
    public let code: Int32

    init(_ description: String, code: Int32 = 1) {
        self.description = description
        self.code = code
    }
}

public enum App {
    public static let defaultPort = 4634

    /// Serves on `port` until killed.
    public static func start(port: Int, version: String, verbose: Bool) async throws {
        let server = try await bind(port: port, version: version, verbose: verbose)
        say("serving on \(url(port: server.port))")
        await server.serve()
    }

    /// Starts serving on `port` until this process exits, and returns once
    /// it's ready for requests.
    public static func startInBackground(port: Int, version: String) async throws {
        _ = try await bind(port: port, version: version, verbose: false)
    }

    /// Opens the server on `port` in the browser, first starting one in this
    /// process if none is running.
    public static func open(port: Int, version: String, verbose: Bool) async throws {
        if let running = await probe(port: port) {
            if running != version {
                say("warning: the server is \(running) but this is \(version); "
                    + "restart it to update")
            }
            say(url(port: port))
            openBrowser(url: url(port: port))
            return
        }
        let server = try await bind(port: port, version: version, verbose: verbose)
        say("serving on \(url(port: server.port)); "
            + "press Ctrl-C or close this window to stop it")
        openBrowser(url: url(port: server.port))
        await server.serve()
    }

    public static func importCharacter(path: String) async throws {
        do {
            let data = try Data(contentsOf: URL(fileURLWithPath: path))
            let character = try PlayerCharacter.read(data: data)
            try await CharacterStore(directory: directory).add(character)
            say("imported \(character.name)")
        } catch {
            throw ExitError("error: cannot import \(path): \(error)")
        }
    }

    /// `$XDG_CONFIG_HOME/fireball`, defaulting to `~/.config/fireball`. On
    /// Windows, `%APPDATA%\fireball`.
    static var directory: URL {
#if os(Windows)
        let variable = "APPDATA"
#else
        let variable = "XDG_CONFIG_HOME"
#endif
        let config = ProcessInfo.processInfo.environment[variable] ?? ""
        let base = config.isEmpty
            ? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config")
            : URL(fileURLWithPath: config)
        return base.appendingPathComponent("fireball")
    }

    public static func url(port: Int) -> String { "http://127.0.0.1:\(port)/" }

    private static func bind(port: Int, version: String, verbose: Bool) async throws -> Server {
        Logger.verbose = verbose
        do {
            Logger.file = try LogFile(file: directory.appendingPathComponent("fireball.log"))
        } catch {
            Logger.warn("cannot log to a file: \(error)")
        }
        let system = ProcessInfo.processInfo.operatingSystemVersionString
        Logger.debug("starting \(version) on port \(port), \(system)")
        try await migrate(port: port)
        do {
            return try await Server(
                handler: Router(version: version, directory: directory),
                port: port,
            )
        } catch {
            Logger.debug("cannot bind port \(port): \(error)")
            if let running = await probe(port: port) {
                throw ExitError("error: fireball \(running) is already running on port \(port)")
            }
            throw ExitError("error: cannot bind port \(port): \(error)")
        }
    }

    private static func migrate(port: Int) async throws {
        let migration = Migration(directory: directory)
        // An older server that's still running needs its files where they are.
        guard migration.isNeeded, await probe(port: port) == nil else { return }
        do {
            try migration.run()
            Logger.debug("moved packs to where this version keeps them")
        } catch {
            Logger.error("cannot move packs: \(error)")
            throw ExitError("error: cannot move your packs to where this version keeps them: "
                + "\(error.localizedDescription)")
        }
    }

    /// The version of the fireball server on `port`, or nil if none answers.
    public static func probe(port: Int, timeout: TimeInterval = 2) async -> String? {
        guard let url = URL(string: url(port: port) + "api/hello") else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return (try? JSONDecoder().decode(Hello.self, from: data))?.fireball
    }

    private static func say(_ line: String) {
        FileHandle.standardOutput.write(Data("fireball: \(line)\n".utf8))
    }

    /// Failures are silent; the printed URL is the fallback.
    private static func openBrowser(url: String) {
#if os(Windows)
        _ = url.withCString(encodedAs: UTF16.self) { url in
            ShellExecuteW(nil, nil, url, nil, nil, SW_SHOWNORMAL)
        }
#else
#if os(macOS)
        let opener = "open"
#else
        let opener = "xdg-open"
#endif
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [opener, url]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
#endif
    }
}
