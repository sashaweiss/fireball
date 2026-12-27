import SwiftUI

/// The server's status, and a button to open Fireball in the browser.
struct ServerView: View {
    static let size = CGSize(width: 320, height: 160)

    let model: ServerModel

    var body: some View {
        VStack(spacing: 16) {
            Button("Open in Browser") {
                Task {
                    await model.open()
                }
            }
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(isStarting)

            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .textSelection(.enabled)
        }
        .padding(24)
        .frame(width: Self.size.width, height: Self.size.height)
    }

    private var isStarting: Bool {
        switch model.status {
        case .starting: true
        case .running, .runningElsewhere, .failed: false
        }
    }

    private var message: String {
        switch model.status {
        case .starting:
            "Starting…"
        case .running:
            "Fireball is running.\nClosing this window stops it."
        case .runningElsewhere(let version):
            "Fireball \(version) is already running\noutside this app."
        case .failed(let message):
            message
        }
    }
}
