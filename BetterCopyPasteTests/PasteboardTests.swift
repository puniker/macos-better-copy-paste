import AppKit
import XCTest
@testable import BetterCopyPaste

/// Uses a private, uniquely named pasteboard so the general pasteboard is never touched.
final class PasteboardTests: XCTestCase {
    private var pasteboard: NSPasteboard!

    override func setUp() {
        super.setUp()
        pasteboard = NSPasteboard(name: NSPasteboard.Name("BetterCopyPasteTests-\(UUID().uuidString)"))
    }

    override func tearDown() {
        pasteboard.releaseGlobally()
        pasteboard = nil
        super.tearDown()
    }

    private func write(_ string: String) {
        pasteboard.clearContents()
        pasteboard.setString(string, forType: .string)
    }

    // MARK: Reader

    func testReaderReturnsText() {
        write("  hello\n")
        XCTAssertEqual(PasteboardReader().read(from: pasteboard), .text("  hello\n"))
    }

    func testReaderIgnoresEmptyAndWhitespaceOnlyText() {
        XCTAssertNil(PasteboardReader().read(from: pasteboard))
        write("")
        XCTAssertNil(PasteboardReader().read(from: pasteboard))
        write(" \n\t ")
        XCTAssertNil(PasteboardReader().read(from: pasteboard))
    }

    func testReaderAcceptsTextAtSizeLimitAndSkipsLargerText() {
        let limit = CaptureLimits.maxTextBytes
        write(String(repeating: "a", count: limit))
        XCTAssertNotNil(PasteboardReader().read(from: pasteboard))

        write(String(repeating: "a", count: limit + 1))
        XCTAssertNil(PasteboardReader().read(from: pasteboard))
    }

    func testReaderLimitCountsUTF8Bytes() {
        // "é" is 2 bytes in UTF-8.
        write("éé")
        XCTAssertNotNil(PasteboardReader(maxTextBytes: 4).read(from: pasteboard))
        XCTAssertNil(PasteboardReader(maxTextBytes: 3).read(from: pasteboard))
    }

    // MARK: Images

    private let png = TestImages.png(width: 10, height: 10)

    func testImageOnlyGivesImage() {
        pasteboard.clearContents()
        pasteboard.setData(png, forType: .png)
        XCTAssertEqual(PasteboardReader().read(from: pasteboard), .image(data: png, type: .png))
    }

    func testTextListedFirstWinsOverImage() {
        pasteboard.declareTypes([.string, .png], owner: nil)
        pasteboard.setString("caption", forType: .string)
        pasteboard.setData(png, forType: .png)
        XCTAssertEqual(PasteboardReader().read(from: pasteboard), .text("caption"))
    }

    func testImageListedFirstWinsOverText() {
        pasteboard.declareTypes([.tiff, .png, .string], owner: nil)
        pasteboard.setData(png, forType: .tiff)
        pasteboard.setData(png, forType: .png)
        pasteboard.setString("caption", forType: .string)
        // PNG is preferred over TIFF even though TIFF is listed first.
        XCTAssertEqual(PasteboardReader().read(from: pasteboard), .image(data: png, type: .png))
    }

    func testBlankTextFallsBackToImage() {
        pasteboard.declareTypes([.string, .png], owner: nil)
        pasteboard.setString("  \n", forType: .string)
        pasteboard.setData(png, forType: .png)
        XCTAssertEqual(PasteboardReader().read(from: pasteboard), .image(data: png, type: .png))
    }

    func testFileCopiesAreIgnored() {
        pasteboard.declareTypes([.fileURL, .png, .string], owner: nil)
        pasteboard.setString("file:///tmp/a.png", forType: .fileURL)
        pasteboard.setData(png, forType: .png)
        pasteboard.setString("a.png", forType: .string)
        XCTAssertNil(PasteboardReader().read(from: pasteboard))
    }

    func testImageSizeLimit() {
        pasteboard.clearContents()
        pasteboard.setData(png, forType: .png)
        XCTAssertNotNil(PasteboardReader(maxImageBytes: png.count).read(from: pasteboard))
        XCTAssertNil(PasteboardReader(maxImageBytes: png.count - 1).read(from: pasteboard))
    }

    // MARK: Monitor

    @MainActor
    func testMonitorCapturesOnlyNewChanges() {
        write("already there")
        let monitor = PasteboardMonitor(pasteboard: pasteboard, workspaceNotificationCenter: NotificationCenter())
        var captured: [CaptureRequest] = []
        monitor.onCapture = { captured.append($0) }

        monitor.poll()
        XCTAssertTrue(captured.isEmpty, "Content present before monitoring must not be captured")

        write("new")
        monitor.poll()
        monitor.poll()
        XCTAssertEqual(captured.count, 1)
        XCTAssertEqual(captured.first.flatMap { $0.reader.read(from: $0.pasteboard) }, .text("new"))
        XCTAssertEqual(captured.first?.changeCount, pasteboard.changeCount)
    }

    @MainActor
    func testMonitorSkipsIgnoredChangeCountsAndFilteredChanges() {
        let monitor = PasteboardMonitor(pasteboard: pasteboard, workspaceNotificationCenter: NotificationCenter())
        var captured: [CaptureRequest] = []
        monitor.onCapture = { captured.append($0) }

        write("own write")
        monitor.ignoreChangeCount(pasteboard.changeCount)
        monitor.poll()
        XCTAssertTrue(captured.isEmpty)

        monitor.shouldCapture = { _, _ in false }
        write("filtered")
        monitor.poll()
        XCTAssertTrue(captured.isEmpty)

        monitor.shouldCapture = { _, _ in true }
        write("accepted")
        monitor.poll()
        XCTAssertEqual(captured.count, 1)
        XCTAssertEqual(captured.first?.changeCount, pasteboard.changeCount)
    }

    @MainActor
    func testMonitorStartStop() {
        let monitor = PasteboardMonitor(pasteboard: pasteboard, workspaceNotificationCenter: NotificationCenter())
        XCTAssertFalse(monitor.isRunning)
        monitor.start()
        XCTAssertTrue(monitor.isRunning)
        monitor.stop()
        XCTAssertFalse(monitor.isRunning)
    }
}
