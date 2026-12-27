import AppKit

@main
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = ServerModel()
    private var mainWindowController: MainWindowController?

    static func main() {
        let application = NSApplication.shared
        // `NSApplication.delegate` is weak, but `run()` doesn't return until
        // the app quits, so this keeps the delegate alive.
        let delegate = AppDelegate()
        application.delegate = delegate
        application.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.mainMenu = makeMainMenu()

        Task {
            await model.start()
        }

        let mainWindowController = MainWindowController(model: model)
        mainWindowController.showWindow(nil)
        self.mainWindowController = mainWindowController

        NSApplication.shared.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    /// The Fireball and Window menus.
    private func makeMainMenu() -> NSMenu {
        let appName = ProcessInfo.processInfo.processName

        let appMenu = NSMenu()
        appMenu.addItem(
            withTitle: "About \(appName)",
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: "",
        )
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: "Quit \(appName)",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q",
        )

        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(
            withTitle: "Minimize",
            action: #selector(NSWindow.performMiniaturize(_:)),
            keyEquivalent: "m",
        )
        NSApplication.shared.windowsMenu = windowMenu

        let mainMenu = NSMenu()
        for menu in [appMenu, windowMenu] {
            let item = mainMenu.addItem(withTitle: menu.title, action: nil, keyEquivalent: "")
            item.submenu = menu
        }
        return mainMenu
    }
}
