import AppKit
import SwiftUI

/// The app's one window. Closing it quits the app, which stops the server.
final class MainWindowController: NSWindowController {
    init(model: ServerModel) {
        let window = NSWindow(
            contentViewController: NSHostingController(rootView: ServerView(model: model)),
        )
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.title = ProcessInfo.processInfo.processName
        // The view hasn't been laid out yet, so size the window to center it.
        window.setContentSize(ServerView.size)
        window.center()
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }
}
