import AppKit
import SwiftUI

/// Where the panel should appear.
enum PanelAnchor: Equatable {
    /// Below the menu bar icon; the rect is the button frame in screen coordinates.
    case statusItem(CGRect)
    /// Next to the mouse cursor, on the screen that contains it.
    case mouse
}

/// Pure placement math, kept separate from AppKit so it can be unit tested.
enum PanelPlacement {
    /// Vertical gap between the status item and the panel.
    static let statusItemGap: CGFloat = 4
    /// Distance between the cursor and the panel's top-left corner.
    static let cursorOffset: CGFloat = 4

    /// Frame whose top-left corner sits just below the left edge of `itemFrame`, kept inside
    /// `visibleFrame`.
    static func frame(for size: CGSize, belowStatusItem itemFrame: CGRect, visibleFrame: CGRect) -> CGRect {
        let origin = CGPoint(x: itemFrame.minX, y: itemFrame.minY - statusItemGap - size.height)
        return clamp(CGRect(origin: origin, size: size), to: visibleFrame)
    }

    /// Frame whose top-left corner sits just below and to the right of `cursor`, kept inside
    /// `visibleFrame`.
    static func frame(for size: CGSize, atCursor cursor: CGPoint, visibleFrame: CGRect) -> CGRect {
        let origin = CGPoint(x: cursor.x + cursorOffset, y: cursor.y - cursorOffset - size.height)
        return clamp(CGRect(origin: origin, size: size), to: visibleFrame)
    }

    /// Moves `frame` so it lies within `visibleFrame`. If it does not fit, the top-left corner
    /// wins.
    static func clamp(_ frame: CGRect, to visibleFrame: CGRect) -> CGRect {
        var result = frame
        result.origin.x = max(visibleFrame.minX, min(frame.minX, visibleFrame.maxX - frame.width))
        result.origin.y = min(visibleFrame.maxY - frame.height, max(frame.minY, visibleFrame.minY))
        return result
    }

    /// Visible frame of the screen containing `point`, falling back to `fallback`.
    static func visibleFrame(
        containing point: CGPoint,
        screens: [(frame: CGRect, visibleFrame: CGRect)],
        fallback: CGRect
    ) -> CGRect {
        screens.first { NSMouseInRect(point, $0.frame, false) }?.visibleFrame ?? fallback
    }
}

/// Owns the history panel and its view model, and coordinates showing, hiding and picking.
@MainActor
final class PanelController: NSObject, NSWindowDelegate {
    static let panelSize = CGSize(width: 360, height: 420)

    let viewModel: HistoryViewModel
    private let pasteService: PasteService
    private let panel: HistoryPanel
    private var keyMonitor: Any?
    /// When the panel was last closed because it lost key status (see `toggle`).
    private var lastResignHide: Date?
    private var isHiding = false
    /// App that was frontmost when the panel opened; focus returns to it after picking.
    private var previousApp: NSRunningApplication?

    init(viewModel: HistoryViewModel, pasteService: PasteService, thumbnails: ThumbnailCache?) {
        self.viewModel = viewModel
        self.pasteService = pasteService
        panel = HistoryPanel(contentSize: Self.panelSize)
        super.init()

        panel.delegate = self
        panel.onCancel = { [weak self] in self?.cancel() }
        panel.setContent(HistoryView(viewModel: viewModel, thumbnails: thumbnails))
        viewModel.onActivate = { [weak self] item in self?.pick(item) }
    }

    var isVisible: Bool { panel.isVisible }

    func toggle(anchor: PanelAnchor) {
        if panel.isVisible {
            hide(restoringFocus: true)
        } else if let lastResignHide, Date().timeIntervalSince(lastResignHide) < 0.3 {
            // The click that triggered this toggle already closed the panel by taking key status.
            self.lastResignHide = nil
        } else {
            show(anchor: anchor)
        }
    }

    func show(anchor: PanelAnchor) {
        rememberPreviousApp()
        panel.setFrame(frame(for: anchor), display: false)
        viewModel.setVisible(true)
        // Becomes key without activating the app: the previous app stays frontmost.
        panel.makeKeyAndOrderFront(nil)
    }

    /// Hides the panel. Pass `restoringFocus: false` when another app already took focus (for
    /// example, the user clicked outside the panel), so it is not stolen back.
    func hide(restoringFocus: Bool) {
        guard panel.isVisible, !isHiding else { return }
        isHiding = true
        defer { isHiding = false }
        panel.orderOut(nil)
        viewModel.setVisible(false)
        removeKeyMonitor()
        if restoringFocus {
            restorePreviousApp()
        }
        previousApp = nil
    }

    private func pick(_ item: ClipItem) {
        // Hide first so the previous app is frontmost again before the paste keystroke.
        hide(restoringFocus: true)
        Task { await pasteService.paste(item) }
    }

    // MARK: Focus

    private func rememberPreviousApp() {
        let frontmost = NSWorkspace.shared.frontmostApplication
        previousApp = frontmost == NSRunningApplication.current ? nil : frontmost
    }

    /// The panel never activates the app, so the previous app normally keeps focus; this only
    /// acts if something else became frontmost while the panel was open.
    private func restorePreviousApp() {
        guard let previousApp, !previousApp.isTerminated,
              NSWorkspace.shared.frontmostApplication != previousApp
        else { return }
        previousApp.activate(options: [])
    }

    private func frame(for anchor: PanelAnchor) -> CGRect {
        let size = Self.panelSize
        switch anchor {
        case let .statusItem(itemFrame):
            let center = CGPoint(x: itemFrame.midX, y: itemFrame.midY)
            return PanelPlacement.frame(
                for: size,
                belowStatusItem: itemFrame,
                visibleFrame: Self.visibleFrame(containing: center)
            )
        case .mouse:
            let cursor = NSEvent.mouseLocation
            return PanelPlacement.frame(
                for: size,
                atCursor: cursor,
                visibleFrame: Self.visibleFrame(containing: cursor)
            )
        }
    }

    private static func visibleFrame(containing point: CGPoint) -> CGRect {
        PanelPlacement.visibleFrame(
            containing: point,
            screens: NSScreen.screens.map { ($0.frame, $0.visibleFrame) },
            fallback: NSScreen.main?.visibleFrame ?? CGRect(origin: .zero, size: panelSize)
        )
    }

    // MARK: Keyboard

    /// Arrow keys, Return and Esc are routed to the view model while the panel is key.
    /// (`onKeyPress` would do this in SwiftUI but requires macOS 14.)
    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // Local monitors run on the main thread.
            let consumed = MainActor.assumeIsolated {
                guard let self, event.window === self.panel else { return false }
                return self.handleKey(event)
            }
            return consumed ? nil : event
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        keyMonitor = nil
    }

    /// Handles the panel shortcuts (see `PanelKeyHandling`) before the search field sees them.
    private func handleKey(_ event: NSEvent) -> Bool {
        let hasMarkedText = (panel.firstResponder as? NSTextView)?.hasMarkedText() ?? false
        guard let action = PanelKeyHandling.action(
            keyCode: event.keyCode,
            modifiers: event.modifierFlags,
            hasMarkedText: hasMarkedText,
            queryIsEmpty: viewModel.query.isEmpty
        ) else { return false }

        switch action {
        case .moveUp:
            viewModel.moveSelection(.up)
        case .moveDown:
            viewModel.moveSelection(.down)
        case .activate:
            viewModel.activateSelection()
        case .clearQuery:
            viewModel.clearQuery()
        case .close:
            hide(restoringFocus: true)
        case .togglePin:
            Task { await viewModel.togglePinSelection() }
        case .delete:
            Task { await viewModel.deleteSelection() }
        }
        return true
    }

    /// Esc reaching the panel itself: clears the search first, closes when there is nothing
    /// to clear.
    private func cancel() {
        if !viewModel.clearQuery() {
            hide(restoringFocus: true)
        }
    }

    // MARK: NSWindowDelegate

    func windowDidBecomeKey(_ notification: Notification) {
        installKeyMonitor()
    }

    func windowDidResignKey(_ notification: Notification) {
        guard panel.isVisible, !isHiding else { return }
        lastResignHide = Date()
        hide(restoringFocus: false)
    }
}
