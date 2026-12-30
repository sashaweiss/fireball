import AppKit
import UniformTypeIdentifiers
import WebKit

private extension NSToolbarItem.Identifier {
    static let back = NSToolbarItem.Identifier("back")
    static let forward = NSToolbarItem.Identifier("forward")
}

// MARK: -

/// A web view of the site, in a window that can be a tab of another.
final class TabController: NSWindowController, NSWindowDelegate, WKNavigationDelegate,
    WKUIDelegate, WKDownloadDelegate, NSToolbarDelegate
{
    private unowned let appDelegate: AppDelegate
    private let webView: WKWebView
    private var observations: [NSKeyValueObservation] = []
    /// The player agreed to lose any unsaved changes.
    private var isClosing = false

    init(appDelegate: AppDelegate) {
        self.appDelegate = appDelegate
        let configuration = WKWebViewConfiguration()
        // It could ask others about addresses, and they're all on this Mac.
        configuration.preferences.isFraudulentWebsiteWarningEnabled = false
        configuration.userContentController.addUserScript(WKUserScript(
            source: Self.noteAccepted,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true,
        ))
        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.allowsBackForwardNavigationGestures = true

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1280, height: 900),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: true,
        )
        window.title = ProcessInfo.processInfo.processName
        window.contentMinSize = NSSize(width: 400, height: 300)
        window.contentView = webView
        window.tabbingMode = .preferred
        super.init(window: window)

        window.delegate = self
        webView.navigationDelegate = self
        webView.uiDelegate = self
        observations.append(webView.observe(\.title) { [weak window] webView, _ in
            MainActor.assumeIsolated {
                guard let title = webView.title, !title.isEmpty else { return }
                window?.title = title
            }
        })

        let toolbar = NSToolbar(identifier: "Main")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar
        window.toolbarStyle = .unifiedCompact
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    /// Puts the window where the last one was.
    func restoreFrame() {
        window?.center()
        window?.setFrameAutosaveName("Main")
    }

    func load(url: URL) {
        webView.load(URLRequest(url: url))
    }

    // MARK: - Unsaved changes

    /// Asks before losing unsaved changes. WebKit ignores the page's own
    /// warning, so this checks whether it has one.
    func canLeavePage() async -> Bool {
        let script = """
        const event = new Event("beforeunload", { cancelable: true });
        return !window.dispatchEvent(event);
        """
        let result = try? await webView.callAsyncJavaScript(script, contentWorld: .page)
        guard result as? Bool == true, let window else { return true }

        window.makeKeyAndOrderFront(nil)
        let alert = NSAlert()
        alert.messageText = "Leave without saving?"
        alert.informativeText = "Your changes will be lost."
        alert.addButton(withTitle: "Stay")
        alert.addButton(withTitle: "Leave").hasDestructiveAction = true
        return await alert.beginSheetModal(for: window) == .alertSecondButtonReturn
    }

    // MARK: - Menu actions

    /// For New Tab, and the tab bar's button.
    override func newWindowForTab(_ sender: Any?) {
        appDelegate.openTab(url: AppDelegate.home, neighbor: self, isSelected: true)
    }

    @objc
    func openInBrowser(_ sender: Any?) {
        NSWorkspace.shared.open(webView.url ?? AppDelegate.home)
    }

    /// Goes to a tab by its number, from the menu item's tag. 9 is the last tab.
    @objc
    func selectTab(_ sender: NSMenuItem) {
        guard let tabs = window?.tabGroup?.windows else { return }
        let index = sender.tag == 9 ? tabs.count - 1 : sender.tag - 1
        guard tabs.indices.contains(index) else { return }
        tabs[index].makeKeyAndOrderFront(nil)
    }

    @objc
    func showPreviousTab(_ sender: Any?) {
        window?.selectPreviousTab(sender)
    }

    @objc
    func showNextTab(_ sender: Any?) {
        window?.selectNextTab(sender)
    }

    @objc
    func resetZoom(_ sender: Any?) {
        webView.pageZoom = 1
    }

    @objc
    func zoomIn(_ sender: Any?) {
        webView.pageZoom = min(webView.pageZoom * 1.1, 3)
    }

    @objc
    func zoomOut(_ sender: Any?) {
        webView.pageZoom = max(webView.pageZoom / 1.1, 0.5)
    }

    // MARK: - NSToolbarDelegate

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.back, .forward]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.back, .forward]
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool,
    ) -> NSToolbarItem? {
        switch itemIdentifier {
        case .back:
            historyItem(
                identifier: .back,
                label: "Back",
                symbol: "chevron.backward",
                action: #selector(WKWebView.goBack(_:)),
                isEnabled: \.canGoBack,
            )
        case .forward:
            historyItem(
                identifier: .forward,
                label: "Forward",
                symbol: "chevron.forward",
                action: #selector(WKWebView.goForward(_:)),
                isEnabled: \.canGoForward,
            )
        default: nil
        }
    }

    private func historyItem(
        identifier: NSToolbarItem.Identifier,
        label: String,
        symbol: String,
        action: Selector,
        isEnabled: KeyPath<WKWebView, Bool>,
    ) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.label = label
        item.toolTip = label
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        item.isBordered = true
        item.isNavigational = true
        item.target = webView
        item.action = action
        item.autovalidates = false
        observations.append(webView
            .observe(isEnabled, options: [.initial, .new]) { [weak item] _, change in
                MainActor.assumeIsolated {
                    item?.isEnabled = change.newValue ?? false
                }
            })
        return item
    }

    // MARK: - NSWindowDelegate

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if isClosing { return true }
        Task {
            guard await canLeavePage() else { return }
            isClosing = true
            sender.close()
        }
        return false
    }

    func windowWillClose(_ notification: Notification) {
        appDelegate.didClose(tab: self)
    }

    // MARK: - WKNavigationDelegate

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
    ) async -> WKNavigationActionPolicy {
        guard let url = navigationAction.request.url else { return .cancel }
        if navigationAction.shouldPerformDownload { return .download }
        guard isOnSite(url: url) else {
            openElsewhere(url: url)
            return .cancel
        }
        switch navigationAction.navigationType {
        case .linkActivated where navigationAction.modifierFlags.contains(.command):
            let isSelected = navigationAction.modifierFlags.contains(.shift)
            appDelegate.openTab(url: url, neighbor: self, isSelected: isSelected)
            return .cancel
        case .linkActivated, .formSubmitted, .backForward, .reload, .formResubmitted, .other:
            return await canLeavePage() ? .allow : .cancel
        @unknown default:
            return .allow
        }
    }

    /// If the server was running elsewhere and stopped, starts one here.
    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error,
    ) {
        guard
            let error = error as? URLError,
            error.code == .cannotConnectToHost,
            let url = error.failingURL
        else { return }
        Task {
            await appDelegate.startServer()
            load(url: url)
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    func webView(
        _ webView: WKWebView,
        navigationAction: WKNavigationAction,
        didBecome download: WKDownload,
    ) {
        download.delegate = self
    }

    private func isOnSite(url: URL) -> Bool {
        url.host() == AppDelegate.home.host() && url.port == AppDelegate.home.port
    }

    private func openElsewhere(url: URL) {
        // Anything else could open other apps.
        guard ["http", "https"].contains(url.scheme) else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: - WKUIDelegate

    /// For Open Link in New Window.
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures,
    ) -> WKWebView? {
        guard let url = navigationAction.request.url else { return nil }
        if isOnSite(url: url) {
            appDelegate.openTab(url: url, neighbor: self, isSelected: true)
        } else {
            openElsewhere(url: url)
        }
        return nil
    }

    func webView(
        _ webView: WKWebView,
        runOpenPanelWith parameters: WKOpenPanelParameters,
        initiatedByFrame frame: WKFrameInfo,
    ) async -> [URL]? {
        guard let window else { return nil }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        let accepted = try? await webView.evaluateJavaScript(Self.readAccepted) as? String
        panel.allowedContentTypes = Self.contentTypes(accepted: accepted ?? "")
        return await panel.beginSheetModal(for: window) == .OK ? panel.urls : nil
    }

    // WebKit doesn't say what a file input accepts, so the page notes it when
    // one is clicked.
    private static let noteAccepted = """
    document.addEventListener("click", (event) => {
      if (event.target instanceof HTMLInputElement && event.target.type === "file") {
        window.fireballAccepted = event.target.accept;
      }
    }, true);
    """
    private static let readAccepted = "window.fireballAccepted ?? ''"

    /// From an `accept` attribute, such as `.json,application/json` or
    /// `image/*`. Empty for any file.
    private static func contentTypes(accepted: String) -> [UTType] {
        accepted.split(separator: ",").compactMap {
            let type = $0.trimmingCharacters(in: .whitespaces)
            if type == "image/*" { return .image }
            return type.hasPrefix(".")
                ? UTType(filenameExtension: String(type.dropFirst()))
                : UTType(mimeType: type)
        }
    }

    // MARK: - WKDownloadDelegate

    func download(
        _ download: WKDownload,
        decideDestinationUsing response: URLResponse,
        suggestedFilename: String,
    ) async -> URL? {
        guard let window else { return nil }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedFilename
        guard await panel.beginSheetModal(for: window) == .OK, let url = panel.url else {
            return nil
        }
        // The player agreed to replace it, and WebKit won't.
        try? FileManager.default.removeItem(at: url)
        return url
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        guard let window, (error as? URLError)?.code != .cancelled else { return }
        NSAlert(error: error).beginSheetModal(for: window)
    }
}
