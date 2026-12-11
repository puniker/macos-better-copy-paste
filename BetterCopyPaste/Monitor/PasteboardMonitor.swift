import AppKit
import os

/// Apps that may have produced a pasteboard change.
struct CaptureSource: Equatable, Sendable {
    /// App the change is attributed to (see `PasteboardMonitor`).
    let sourceBundleID: String?
    /// Every app that was frontmost at some point since the previous poll, `sourceBundleID`
    /// included. Exclusions are checked against all of them.
    let candidateBundleIDs: Set<String>
}

/// A pasteboard change accepted by the monitor, still unread. `CapturePipeline` reads it in
/// the background and drops it if the pasteboard changed again in the meantime.
///
/// `@unchecked Sendable` because of `NSPasteboard`: it is only read from the pipeline's serial
/// consumer, and the app's own writes (on the main thread) bump `changeCount`, so a read that
/// crosses one of them is discarded by the `changeCount` check.
struct CaptureRequest: @unchecked Sendable {
    let pasteboard: NSPasteboard
    let changeCount: Int
    let sourceBundleID: String?
    /// Reader with the limits in effect when the change was detected.
    let reader: any PasteboardReading
}

/// A clipboard change read and ready to be stored.
struct CapturedClip: Sendable {
    let content: PasteboardContent
    let sourceBundleID: String?
    let changeCount: Int
}

/// Detects pasteboard changes by polling `changeCount`.
///
/// On the main thread it only detects changes, applies `shouldCapture` (types and apps, never
/// contents) and hands a `CaptureRequest` to `onCapture`; the contents are read later, off the
/// main thread. An idle tick reads only `changeCount` and the frontmost app.
///
/// Source app: the pasteboard does not say who wrote it, so it is inferred from the apps that
/// were frontmost between two polls. The change is attributed to the app that was frontmost at
/// the previous poll (the usual case: copy, then maybe switch apps before the next poll); if
/// that is unknown, to the first app activated since then; otherwise to the current one.
/// Exclusions are checked against all of them, so copying in an excluded app and switching
/// away with ⌘Tab before the next poll is still excluded.
@MainActor
final class PasteboardMonitor {
    /// Called for every accepted change.
    var onCapture: (@MainActor (CaptureRequest) -> Void)?

    /// Evaluated before anything is read from the pasteboard; returning `false` drops the
    /// change. The app plugs `PrivacyFilter` in here.
    var shouldCapture: (@MainActor (NSPasteboard, CaptureSource) -> Bool)?

    /// Replaceable so limits can follow preference changes.
    var reader: any PasteboardReading

    private let pasteboard: NSPasteboard
    private let interval: TimeInterval
    private let workspaceNotificationCenter: NotificationCenter
    private let frontmostBundleID: @MainActor () -> String?
    private let logger = Logger(subsystem: AppPaths.bundleIdentifier, category: "PasteboardMonitor")

    private var timer: Timer?
    private var activationObserver: NSObjectProtocol?
    private var lastChangeCount: Int
    private var ignoredChangeCounts: Set<Int> = []
    /// Frontmost app at the previous poll: start of the current attribution window.
    private var frontmostAtLastPoll: String?
    /// Apps activated since the previous poll, in order.
    private var activatedSinceLastPoll: [String] = []

    init(
        pasteboard: NSPasteboard = .general,
        interval: TimeInterval = 0.5,
        reader: any PasteboardReading = PasteboardReader(),
        workspaceNotificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
        frontmostBundleID: @escaping @MainActor () -> String? = {
            NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        }
    ) {
        self.pasteboard = pasteboard
        self.interval = interval
        self.reader = reader
        self.workspaceNotificationCenter = workspaceNotificationCenter
        self.frontmostBundleID = frontmostBundleID
        self.lastChangeCount = pasteboard.changeCount
        self.frontmostAtLastPoll = frontmostBundleID()
    }

    var isRunning: Bool { timer != nil }

    /// Starts polling. Whatever is already on the pasteboard is not captured.
    func start() {
        guard timer == nil else { return }
        lastChangeCount = pasteboard.changeCount
        frontmostAtLastPoll = frontmostBundleID()
        activatedSinceLastPoll = []

        activationObserver = workspaceNotificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bundleID = app?.bundleIdentifier
            // Delivered on the main queue.
            MainActor.assumeIsolated {
                self?.noteActivation(of: bundleID)
            }
        }

        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            // Scheduled on the main run loop, so the block always runs on the main thread.
            MainActor.assumeIsolated {
                self.poll()
            }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        logger.debug("Pasteboard monitor started")
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let activationObserver {
            workspaceNotificationCenter.removeObserver(activationObserver)
        }
        activationObserver = nil
        logger.debug("Pasteboard monitor stopped")
    }

    /// Marks a change produced by the app itself (e.g. pasting an entry) so it is not captured.
    func ignoreChangeCount(_ changeCount: Int) {
        ignoredChangeCounts.insert(changeCount)
    }

    /// Records an app activation. Called by the workspace observer; internal for tests.
    func noteActivation(of bundleID: String?) {
        guard let bundleID, activatedSinceLastPoll.last != bundleID else { return }
        activatedSinceLastPoll.append(bundleID)
    }

    /// Checks the pasteboard once. Called by the timer; internal so tests can drive it.
    func poll() {
        let changeCount = pasteboard.changeCount
        let frontmost = frontmostBundleID()
        let previousFrontmost = frontmostAtLastPoll
        let activated = activatedSinceLastPoll
        // Every poll, with or without a change, starts a new window.
        frontmostAtLastPoll = frontmost
        activatedSinceLastPoll = []

        guard changeCount != lastChangeCount else { return }
        lastChangeCount = changeCount

        let isOwnChange = ignoredChangeCounts.contains(changeCount)
        // Counts at or below the current one can never match again.
        ignoredChangeCounts = ignoredChangeCounts.filter { $0 > changeCount }
        guard !isOwnChange else { return }

        let source = CaptureSource(
            sourceBundleID: previousFrontmost ?? activated.first ?? frontmost,
            candidateBundleIDs: Set(activated + [previousFrontmost, frontmost].compactMap { $0 })
        )
        // Privacy checks run before any content is read.
        if let shouldCapture, !shouldCapture(pasteboard, source) {
            return
        }
        onCapture?(CaptureRequest(
            pasteboard: pasteboard,
            changeCount: changeCount,
            sourceBundleID: source.sourceBundleID,
            reader: reader
        ))
    }
}
