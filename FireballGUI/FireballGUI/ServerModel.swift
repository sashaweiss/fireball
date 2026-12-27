import AppKit
import FireballCore
import Observation

/// Runs the server in this process, unless one is already running elsewhere
/// (e.g., from `fireball start`).
@Observable
final class ServerModel {
    enum Status {
        case starting
        case running
        case runningElsewhere(version: String)
        case failed(message: String)
    }

    private(set) var status: Status = .starting

    private let port = App.defaultPort
    private let version =
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"

    func start() async {
        status = .starting
        if let version = await App.probe(port: port) {
            status = .runningElsewhere(version: version)
            return
        }
        do {
            try await App.startInBackground(port: port, version: version)
            status = .running
        } catch {
            status = .failed(message: "\(error)")
        }
    }

    /// Opens Fireball in the browser, first starting the server if it isn't
    /// running.
    func open() async {
        switch status {
        case .running:
            break
        case .starting, .runningElsewhere, .failed:
            // A server running elsewhere may have stopped since.
            await start()
        }
        switch status {
        case .running, .runningElsewhere:
            if let url = URL(string: App.url(port: port)) {
                NSWorkspace.shared.open(url)
            }
        case .starting, .failed:
            break
        }
    }
}
