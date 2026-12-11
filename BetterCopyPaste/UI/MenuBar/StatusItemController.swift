import AppKit

/// Menu bar icon: left click toggles the history panel, right click (or Control-click) shows
/// the app menu.
@MainActor
final class StatusItemController: NSObject {
    /// Called on left click with the button frame in screen coordinates. When `nil` (for example
    /// if the history could not be opened), left click shows the menu instead.
    var onTogglePanel: ((CGRect) -> Void)?

    /// Opens the settings window. The menu item stays disabled while this is `nil`.
    var onOpenSettings: (() -> Void)? {
        didSet { settingsItem.isEnabled = onOpenSettings != nil }
    }

    /// Clears the history (asking for confirmation first). The menu item stays disabled while
    /// this is `nil`.
    var onClearHistory: (() -> Void)? {
        didSet { clearHistoryItem.isEnabled = onClearHistory != nil }
    }

    private let statusItem: NSStatusItem
    private let menu = NSMenu()
    private let settingsItem: NSMenuItem
    private let clearHistoryItem: NSMenuItem
    private var visibilityObservation: NSKeyValueObservation?

    init(preferences: Preferences, statusBar: NSStatusBar = .system) {
        statusItem = statusBar.statusItem(withLength: NSStatusItem.variableLength)
        settingsItem = NSMenuItem(
            title: String(localized: "Settings…"),
            action: #selector(openSettings(_:)),
            keyEquivalent: ","
        )
        clearHistoryItem = NSMenuItem(
            title: String(localized: "Clear History…"),
            action: #selector(clearHistory(_:)),
            keyEquivalent: ""
        )
        super.init()

        if let button = statusItem.button {
            button.image = NSImage(
                systemSymbolName: "doc.on.clipboard",
                accessibilityDescription: String(localized: "Clipboard history")
            )
            button.image?.isTemplate = true
            button.target = self
            button.action = #selector(buttonClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        buildMenu()

        statusItem.isVisible = preferences.showMenuBarIcon
        visibilityObservation = preferences.observeShowMenuBarIcon { [weak self] isVisible in
            guard let self else { return }
            DispatchQueue.main.async {
                self.statusItem.isVisible = isVisible
            }
        }
    }

    private func buildMenu() {
        // Items are enabled explicitly; "Settings…" waits until a settings window exists.
        menu.autoenablesItems = false

        settingsItem.target = self
        settingsItem.isEnabled = false
        menu.addItem(settingsItem)

        clearHistoryItem.target = self
        clearHistoryItem.isEnabled = false
        menu.addItem(clearHistoryItem)
        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: String(localized: "Quit Better Copy Paste"),
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        quitItem.target = NSApp
        menu.addItem(quitItem)
    }

    @objc private func buttonClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isMenuClick = event?.type == .rightMouseUp
            || event?.modifierFlags.contains(.control) == true
        guard !isMenuClick, let onTogglePanel else {
            showMenu()
            return
        }
        guard let window = sender.window else { return }
        onTogglePanel(window.convertToScreen(sender.convert(sender.bounds, to: nil)))
    }

    /// Shows the menu once without leaving it attached, so left clicks keep reaching the action.
    private func showMenu() {
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func openSettings(_ sender: Any?) {
        onOpenSettings?()
    }

    @objc private func clearHistory(_ sender: Any?) {
        onClearHistory?()
    }
}

/// Confirmation shown before deleting the unpinned history, from the menu bar or settings.
enum ClearHistoryAlert {
    /// Activates the app (a modal alert needs it; this always follows an explicit user action)
    /// and returns whether the user confirmed.
    @MainActor
    static func confirm() -> Bool {
        NSApp.activate(ignoringOtherApps: true)

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "Clear clipboard history?")
        alert.informativeText = String(localized: "All entries except pinned ones will be deleted. This can't be undone.")
        let clearButton = alert.addButton(withTitle: String(localized: "Clear History"))
        // Available since macOS 11, below the deployment target, so no availability check.
        clearButton.hasDestructiveAction = true
        alert.addButton(withTitle: String(localized: "Cancel"))
        return alert.runModal() == .alertFirstButtonReturn
    }
}
