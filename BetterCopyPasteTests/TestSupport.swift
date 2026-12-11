import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import BetterCopyPaste

/// Deterministic clock shared with the store's background queue.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(start: Date = Date(timeIntervalSince1970: 1_700_000_000)) {
        current = start
    }

    var now: Date {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    func advance(by interval: TimeInterval) {
        lock.lock()
        defer { lock.unlock() }
        current = current.addingTimeInterval(interval)
    }
}

/// A `ClipStore` over a database file in a unique temporary directory.
///
/// Unchecked because tests use it sequentially; the database is only touched directly while no
/// store operation is in flight.
final class TemporaryStore: @unchecked Sendable {
    let directory: URL
    let database: SQLiteDatabase
    let clock = TestClock()
    let imageStore: ImageStore
    let store: ClipStore

    init(maintenanceDelay: TimeInterval = ClipStore.defaultMaintenanceDelay) throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("BetterCopyPasteTests-\(UUID().uuidString)", isDirectory: true)
        database = try SQLiteDatabase(url: directory.appendingPathComponent("history.sqlite"))
        let clock = clock
        let imageStore = ImageStore(baseDirectory: directory)
        self.imageStore = imageStore
        store = try ClipStore(
            database: database,
            now: { clock.now },
            maintenanceDelay: maintenanceDelay,
            onFilesRemoved: { imageStore.deleteFiles($0) }
        )
    }

    /// Ingests and inserts `data` as an image, one second after the previous insert.
    @discardableResult
    func insertImage(_ data: Data, historyLimit: Int = 10_000) async throws -> ClipItem {
        clock.advance(by: 1)
        let image = try await imageStore.ingest(data: data, type: "public.png")
        return try await store.insertImage(image, sourceBundleID: nil, historyLimit: historyLimit).item
    }

    func fileExists(_ relativePath: String?) -> Bool {
        guard let relativePath, let url = imageStore.url(forRelativePath: relativePath) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    /// Inserts `texts` in order, one second apart, so the last one ends up first.
    @discardableResult
    func insert(_ texts: [String]) async throws -> [ClipItem] {
        var items: [ClipItem] = []
        for text in texts {
            clock.advance(by: 1)
            items.append(try await store.insertText(text, sourceBundleID: nil, historyLimit: 10_000).item)
        }
        return items
    }

    func remove() {
        try? FileManager.default.removeItem(at: directory)
    }
}

/// Thread-safe accumulator for values reported from `@Sendable` callbacks.
final class Recorder<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [Value] = []

    var values: [Value] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func append(_ value: Value) {
        lock.lock()
        defer { lock.unlock() }
        storage.append(value)
    }
}

/// Polls `condition` on the main actor until it holds or `timeout` expires.
@MainActor
func waitUntil(
    timeout: TimeInterval = 2,
    file: StaticString = #filePath,
    line: UInt = #line,
    _ condition: () async throws -> Bool
) async rethrows {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if try await condition() { return }
        try? await Task.sleep(nanoseconds: 10_000_000)
    }
    XCTFail("Condition not met within \(timeout) s", file: file, line: line)
}

/// Images generated in memory for tests.
enum TestImages {
    /// PNG of the given size filled with a color derived from `seed`, so different seeds give
    /// different bytes.
    static func png(width: Int, height: Int, seed: Int = 0) -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return Data() }
        // Large steps so color management cannot merge neighboring seeds.
        let component = CGFloat((seed * 40) % 256) / 255
        context.setFillColor(CGColor(red: component, green: 0.4, blue: 1 - component, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: max(width / 4, 1), height: max(height / 4, 1)))
        guard let image = context.makeImage() else { return Data() }

        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil)
        else { return Data() }
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationFinalize(destination)
        return output as Data
    }

    /// Pixel size of encoded image data.
    static func pixelSize(of url: URL) -> CGSize? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        return CGSize(width: width, height: height)
    }
}

/// Returns fixed content, whatever the pasteboard holds.
struct StubReader: PasteboardReading {
    let content: PasteboardContent?

    func read(from pasteboard: NSPasteboard) -> PasteboardContent? {
        content
    }
}

/// Simulates another app writing to the pasteboard while the content is being read.
struct ChangingReader: PasteboardReading {
    let content: PasteboardContent

    func read(from pasteboard: NSPasteboard) -> PasteboardContent? {
        pasteboard.clearContents()
        pasteboard.setString("newer", forType: .string)
        return content
    }
}

extension CaptureRequest {
    /// A pasteboard that is never written, so its `changeCount` never moves.
    nonisolated(unsafe) static let idlePasteboard = NSPasteboard(name: NSPasteboard.Name("BetterCopyPasteTests-idle"))

    /// Request whose reader returns `content` and whose pasteboard never changes.
    static func stub(_ content: PasteboardContent?, sourceBundleID: String? = nil) -> CaptureRequest {
        CaptureRequest(
            pasteboard: idlePasteboard,
            changeCount: idlePasteboard.changeCount,
            sourceBundleID: sourceBundleID,
            reader: StubReader(content: content)
        )
    }
}
