import ArgumentParser
import FireballCore
import Foundation

@main
struct Fireball: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "fireball",
        abstract: "Fireball: local DnD character sheets",
        version: version,
        subcommands: [Start.self, Open.self, Import.self],
        // Double-clicking the executable in Finder runs it with no arguments.
        defaultSubcommand: Open.self,
    )
}

struct ServerOptions: ParsableArguments {
    @Option(help: "port to serve on")
    var port = App.defaultPort

    @Flag(help: "log every request to stderr, not just problems")
    var verbose = false
}

struct Start: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Run the server.")

    @OptionGroup var server: ServerOptions

    func run() async throws {
        try await exiting {
            try await App.start(port: server.port, version: version, verbose: server.verbose)
        }
    }
}

struct Open: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Open Fireball in the browser, starting the server if needed.",
    )

    @OptionGroup var server: ServerOptions

    func run() async throws {
        try await exiting {
            try await App.open(port: server.port, version: version, verbose: server.verbose)
        }
    }
}

struct Import: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Add a character from a JSON file.",
    )

    @Argument(completion: .file(extensions: ["json"]))
    var file: String

    func run() async throws {
        try await exiting {
            try await App.importCharacter(path: file)
        }
    }
}

private func exiting(_ body: () async throws -> Void) async throws {
    do {
        try await body()
    } catch let error as ExitError {
        FileHandle.standardError.write(Data((error.description + "\n").utf8))
        throw ExitCode(error.code)
    }
}
