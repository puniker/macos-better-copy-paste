import AppKit
import SwiftUI

/// Owns the settings window. The window and its SwiftUI content are created on demand and
/// released when the window closes, so nothing stays in memory (and no timer runs) while it is
/// closed.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private static let contentSize = CGSize(width: 500, height: 640)
    private static let frameAutosaveName = "SettingsWindow"

    private let makeModel: () -> SettingsModel
    private var window: NSWindow?
    private var model: SettingsModel?

    /// - Parameter makeModel: Builds a fresh model each time the window is opened.
    init(makeModel: @escaping () -> SettingsModel) {
        self.makeModel = makeModel
    }

    func show() {
        let window = self.window ?? makeWindow()
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let model = makeModel()
        self.model = model
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: Self.contentSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: true
        )
        window.title = String(localized: "Better Copy Paste Settings")
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: SettingsView(model: model, preferences: model.preferences))
        window.setContentSize(Self.contentSize)
        window.contentMinSize = CGSize(width: 440, height: 400)
        window.delegate = self
        window.center()
        // Restores the last frame if there is one; otherwise keeps the centered frame.
        window.setFrameAutosaveName(Self.frameAutosaveName)
        return window
    }

    func windowWillClose(_ notification: Notification) {
        model?.stopMonitoring()
        model = nil
        window?.contentViewController = nil
        window?.delegate = nil
        window = nil
    }
}
