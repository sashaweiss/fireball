import AppKit
import FireballCore

@main
final class AppDelegate: NSObject, NSApplicationDelegate {
    static let home = URL(string: App.url(port: App.defaultPort))!

    private var tabs: [TabController] = []

    static func main() {
        let application = NSApplication.shared
        // `NSApplication.delegate` is weak, but `run()` doesn't return until
        // the app quits, so this keeps the delegate alive.
        let delegate = AppDelegate()
        application.delegate = delegate
        application.run()
    }

    // MARK: - Tabs

    /// Opens a tab next to `neighbor`, or in a new window.
    func openTab(url: URL, neighbor: TabController?, isSelected: Bool) {
        let tab = TabController(appDelegate: self)
        tabs.append(tab)
        if let window = tab.window, let neighborWindow = neighbor?.window {
            neighborWindow.addTabbedWindow(window, ordered: .above)
            if isSelected { window.makeKeyAndOrderFront(nil) }
        } else {
            tab.restoreFrame()
            tab.showWindow(nil)
        }
        tab.load(url: url)
    }

    /// Closing the last tab quits, which stops the server.
    func didClose(tab: TabController) {
        tabs.removeAll { $0 === tab }
        if tabs.isEmpty { NSApplication.shared.terminate(nil) }
    }

    /// The Window menu's items for ⌃Tab and ⌃⇧Tab don't work on their own: a
    /// focused web view takes the keys first, and moves focus out of the page.
    private func switchTabsWithControlTab() {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.specialKey == .tab || event.specialKey == .backTab else { return event }
            switch event.modifierFlags.intersection([.control, .shift, .option, .command]) {
            case .control: event.window?.selectNextTab(nil)
            case [.control, .shift]: event.window?.selectPreviousTab(nil)
            default: return event
            }
            return nil
        }
    }

    // MARK: - Server

    /// Starts the server in this process, unless one is already running (e.g.,
    /// from `fireball start`). If it can't, offers to try again or quit.
    func startServer() async {
        let version = Bundle.main
            .infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
        while await App.probe(port: App.defaultPort) == nil {
            do {
                try await App.startInBackground(port: App.defaultPort, version: version)
                return
            } catch {
                let alert = NSAlert()
                alert.messageText = "Fireball couldn't start"
                alert.informativeText = "\(error)"
                alert.addButton(withTitle: "Try Again")
                alert.addButton(withTitle: "Quit")
                guard alert.runModal() == .alertFirstButtonReturn else { exit(1) }
            }
        }
    }

    // MARK: - NSApplicationDelegate

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.mainMenu = MainMenu.make()
        switchTabsWithControlTab()
        Task {
            await startServer()
            openTab(url: Self.home, neighbor: nil, isSelected: true)
            NSApplication.shared.activate()
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !tabs.isEmpty else { return .terminateNow }
        Task {
            for tab in tabs {
                guard await tab.canLeavePage() else {
                    sender.reply(toApplicationShouldTerminate: false)
                    return
                }
            }
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
