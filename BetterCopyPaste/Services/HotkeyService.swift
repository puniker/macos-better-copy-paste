import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    /// Shows or hides the history panel next to the mouse cursor. Default: Option-Command-V.
    static let togglePanel = Self("togglePanel", default: .init(.v, modifiers: [.option, .command]))
}

/// Registers the global keyboard shortcut.
@MainActor
final class HotkeyService {
    private weak var panelController: PanelController?
    private var isStarted = false

    init(panelController: PanelController) {
        self.panelController = panelController
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        // Key down rather than key up: the panel appears as soon as the shortcut is pressed.
        KeyboardShortcuts.onKeyDown(for: .togglePanel) { [weak self] in
            self?.panelController?.toggle(anchor: .mouse)
        }
    }
}
