import AppKit
import os

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let logger = Logger(subsystem: AppPaths.bundleIdentifier, category: "App")

    private var preferences: Preferences?
    private var statusItemController: StatusItemController?
    private var settingsWindowController: SettingsWindowController?
    private var store: ClipStore?
    private var imageStore: ImageStore?
    private var monitor: PasteboardMonitor?
    private var pipeline: CapturePipeline?
    private var pasteService: PasteService?
    private var panelController: PanelController?
    private var hotkeyService: HotkeyService?
    private var imageLimitObservation: NSKeyValueObservation?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // When hosting unit tests, never touch the real database, the general pasteboard or
        // the menu bar.
        guard !Self.isHostingTests else {
            logger.info("Running as test host; capture disabled")
            return
        }

        NSApp.mainMenu = MainMenu.make(settingsTarget: self, settingsAction: #selector(openSettings(_:)))

        let preferences = Preferences()
        self.preferences = preferences
        settingsWindowController = SettingsWindowController { [weak self] in
            SettingsModel(
                preferences: preferences,
                loginItems: LoginItemService(),
                clearHistory: { self?.confirmAndClearHistory() }
            )
        }
        // Created before the database opens so settings and Quit are always reachable from the
        // menu bar, even if the history is unavailable.
        let statusItemController = StatusItemController(preferences: preferences)
        statusItemController.onOpenSettings = { [weak self] in self?.showSettings() }
        self.statusItemController = statusItemController

        Task { await startHistory(preferences: preferences) }
    }

    /// Opening the app again (Finder, Spotlight, Dock) always shows the settings. This is the
    /// usual pattern for menu bar apps and the way back when the menu bar icon is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        monitor?.stop()
        pipeline?.cancel()
        // Compacts the FTS indexes now if deletions are still waiting for it.
        store?.flushPendingMaintenance(timeout: 2)
    }

    @objc private func openSettings(_ sender: Any?) {
        showSettings()
    }

    private func showSettings() {
        settingsWindowController?.show()
    }

    // MARK: History

    private func startHistory(preferences: Preferences) async {
        let imageStore = ImageStore(baseDirectory: AppPaths.supportDirectoryURL)
        let store: ClipStore
        do {
            // Every deletion path reports its image files here.
            store = try await ClipStore.openDefault(onFilesRemoved: { imageStore.deleteFiles($0) })
            try await LaunchTasks.prepareHistory(
                store: store,
                keepHistory: preferences.keepHistory,
                historyLimit: preferences.historyLimit
            )
        } catch {
            // Keep the app alive without history rather than crashing.
            logger.error("Could not open history database: \(String(describing: error), privacy: .public)")
            return
        }
        self.store = store
        self.imageStore = imageStore
        sweepOrphanedImages(store: store, imageStore: imageStore)

        let monitor = PasteboardMonitor(reader: PasteboardReader(maxImageBytes: preferences.maxImageBytes))
        let pipeline = CapturePipeline(store: store, imageStore: imageStore)
        monitor.shouldCapture = { [weak preferences] pasteboard, source in
            // Exclusions are read on every change, so edits in settings apply right away.
            PrivacyFilter.shouldCapture(
                pasteboard: pasteboard,
                source: source,
                excluded: preferences?.excludedBundleIDSet ?? Set(Preferences.defaultExcludedBundleIDs)
            )
        }
        monitor.onCapture = { [weak preferences] request in
            // Read on every capture: a lower limit applies from the next copy (and at launch).
            pipeline.submit(request, historyLimit: preferences?.historyLimit ?? Preferences.defaultHistoryLimit)
        }
        self.monitor = monitor
        self.pipeline = pipeline

        let pasteService = PasteService(store: store, imageStore: imageStore, monitor: monitor)
        self.pasteService = pasteService

        let panelController = PanelController(
            viewModel: HistoryViewModel(store: store),
            pasteService: pasteService,
            thumbnails: ThumbnailCache(imageStore: imageStore)
        )
        self.panelController = panelController

        statusItemController?.onTogglePanel = { [weak panelController] buttonFrame in
            panelController?.toggle(anchor: .statusItem(buttonFrame))
        }
        statusItemController?.onClearHistory = { [weak self] in
            self?.confirmAndClearHistory()
        }

        let hotkeyService = HotkeyService(panelController: panelController)
        hotkeyService.start()
        self.hotkeyService = hotkeyService

        observePreferences(preferences)
        monitor.start()
    }

    /// Hands a new image size limit to the reader while running. A lower history limit is not
    /// applied here: it takes effect on the next copy and at launch, so a stepper slip never
    /// deletes entries on the spot.
    private func observePreferences(_ preferences: Preferences) {
        imageLimitObservation = preferences.observeMaxImageMB { [weak self] in
            guard let self else { return }
            DispatchQueue.main.async { self.applyImageLimit() }
        }
    }

    private func applyImageLimit() {
        guard let monitor, let preferences else { return }
        monitor.reader = PasteboardReader(maxImageBytes: preferences.maxImageBytes)
    }

    /// Asks for confirmation and deletes every unpinned entry (their files go through
    /// `onFilesRemoved`). Shared by the menu bar and the settings window.
    private func confirmAndClearHistory() {
        guard let store, ClearHistoryAlert.confirm() else { return }
        let logger = logger
        Task {
            do {
                try await store.clearUnpinned()
            } catch {
                logger.error("Could not clear history: \(String(describing: error), privacy: .public)")
            }
        }
    }

    /// Removes image files left behind by a crash between writing files and inserting the row.
    /// Files newer than the start of the sweep are kept, so concurrent captures are safe.
    private func sweepOrphanedImages(store: ClipStore, imageStore: ImageStore) {
        let sweepStart = Date()
        let logger = logger
        Task.detached(priority: .background) {
            do {
                let knownPaths = try await store.allFilePaths()
                await imageStore.sweepOrphans(knownPaths: knownPaths, modifiedBefore: sweepStart)
            } catch {
                logger.error("Could not sweep image files: \(String(describing: error), privacy: .public)")
            }
        }
    }

    private static var isHostingTests: Bool {
        let environment = ProcessInfo.processInfo.environment
        return environment["XCTestConfigurationFilePath"] != nil
            || environment["XCTestBundlePath"] != nil
            || environment["XCTestSessionIdentifier"] != nil
    }
}

/// Work done once at launch, before capture starts.
enum LaunchTasks {
    /// With "Keep history after restart" off, the whole history is deleted, pinned entries
    /// included (their image files go through the store's `onFilesRemoved`). With it on, the
    /// history is trimmed to `historyLimit`, which may have been lowered since the last copy.
    static func prepareHistory(store: ClipStore, keepHistory: Bool, historyLimit: Int) async throws {
        if keepHistory {
            try await store.trim(historyLimit: historyLimit)
        } else {
            try await store.clearAll()
        }
    }
}
