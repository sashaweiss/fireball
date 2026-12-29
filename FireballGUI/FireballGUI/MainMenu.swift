import AppKit
import WebKit

enum MainMenu {
    /// AppKit adds what's for tabs to the View and Window menus.
    static func make() -> NSMenu {
        let appName = ProcessInfo.processInfo.processName

        let app = NSMenu()
        add("About \(appName)", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), to: app)
        app.addItem(.separator())
        add("Hide \(appName)", #selector(NSApplication.hide(_:)), key: "h", to: app)
        add(
            "Hide Others",
            #selector(NSApplication.hideOtherApplications(_:)),
            key: "h",
            modifiers: [.command, .option],
            to: app,
        )
        add("Show All", #selector(NSApplication.unhideAllApplications(_:)), to: app)
        app.addItem(.separator())
        add("Quit \(appName)", #selector(NSApplication.terminate(_:)), key: "q", to: app)

        let file = NSMenu(title: "File")
        add("New Tab", #selector(NSResponder.newWindowForTab(_:)), key: "t", to: file)
        add("Open in Browser", #selector(TabController.openInBrowser(_:)), to: file)
        file.addItem(.separator())
        add("Close", #selector(NSWindow.performClose(_:)), key: "w", to: file)

        let edit = NSMenu(title: "Edit")
        add("Undo", Selector(("undo:")), key: "z", to: edit)
        add("Redo", Selector(("redo:")), key: "Z", to: edit)
        edit.addItem(.separator())
        add("Cut", #selector(NSText.cut(_:)), key: "x", to: edit)
        add("Copy", #selector(NSText.copy(_:)), key: "c", to: edit)
        add("Paste", #selector(NSText.paste(_:)), key: "v", to: edit)
        add("Select All", #selector(NSText.selectAll(_:)), key: "a", to: edit)

        let view = NSMenu(title: "View")
        add("Reload", #selector(WKWebView.reload(_:)), key: "r", to: view)
        view.addItem(.separator())
        add("Actual Size", #selector(TabController.resetZoom(_:)), key: "0", to: view)
        add("Zoom In", #selector(TabController.zoomIn(_:)), key: "+", to: view)
        add("Zoom Out", #selector(TabController.zoomOut(_:)), key: "-", to: view)

        let history = NSMenu(title: "History")
        add("Back", #selector(WKWebView.goBack(_:)), key: "[", to: history)
        add("Forward", #selector(WKWebView.goForward(_:)), key: "]", to: history)

        let window = NSMenu(title: "Window")
        add("Minimize", #selector(NSWindow.performMiniaturize(_:)), key: "m", to: window)
        add("Zoom", #selector(NSWindow.performZoom(_:)), to: window)
        addTabShortcuts(to: window)
        NSApplication.shared.windowsMenu = window

        let main = NSMenu()
        for menu in [app, file, edit, view, history, window] {
            let item = main.addItem(withTitle: menu.title, action: nil, keyEquivalent: "")
            item.submenu = menu
        }
        return main
    }

    /// Safari's other shortcuts for tabs. AppKit adds items for ⌃Tab, unless
    /// others have the same actions. These are hidden, and have their own.
    private static func addTabShortcuts(to menu: NSMenu) {
        var items = [
            add(
                "Show Previous Tab",
                #selector(TabController.showPreviousTab(_:)),
                key: "{",
                to: menu,
            ),
            add("Show Next Tab", #selector(TabController.showNextTab(_:)), key: "}", to: menu),
        ]
        for number in 1...9 {
            let title = number == 9 ? "Show Last Tab" : "Show Tab \(number)"
            let action = #selector(TabController.selectTab(_:))
            let item = add(title, action, key: "\(number)", to: menu)
            item.tag = number
            items.append(item)
        }
        for item in items {
            item.isHidden = true
            item.allowsKeyEquivalentWhenHidden = true
        }
    }

    @discardableResult
    private static func add(
        _ title: String,
        _ action: Selector,
        key: String = "",
        modifiers: NSEvent.ModifierFlags = .command,
        to menu: NSMenu,
    ) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        return item
    }
}
