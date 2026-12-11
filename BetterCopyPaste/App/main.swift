import AppKit

MainActor.assumeIsolated {
    let app = NSApplication.shared
    // `NSApplication.delegate` is weak: keep the delegate alive for the whole run loop.
    let delegate = AppDelegate()
    app.delegate = delegate
    withExtendedLifetime(delegate) {
        app.run()
    }
}
