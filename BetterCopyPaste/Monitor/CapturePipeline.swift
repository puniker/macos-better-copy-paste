import Foundation
import os

/// Reads and stores pasteboard changes off the main thread: a single long-lived background
/// consumer handles them one by one, in capture order. Because it is serial, checking for an
/// existing image and inserting it cannot race.
final class CapturePipeline: Sendable {
    private struct Job: Sendable {
        let request: CaptureRequest
        let historyLimit: Int
    }

    private let continuation: AsyncStream<Job>.Continuation
    private let consumer: Task<Void, Never>

    /// Images are dropped when `imageStore` is `nil`.
    init(store: ClipStore, imageStore: ImageStore?) {
        let (stream, continuation) = AsyncStream.makeStream(of: Job.self)
        self.continuation = continuation
        consumer = Task.detached(priority: .utility) {
            let logger = Logger(subsystem: AppPaths.bundleIdentifier, category: "CapturePipeline")
            for await job in stream {
                guard !Task.isCancelled else { break }
                guard let clip = Self.read(job.request, logger: logger) else { continue }
                do {
                    try await Self.store(clip, historyLimit: job.historyLimit, in: store, imageStore: imageStore)
                } catch {
                    logger.error("Could not store clip: \(String(describing: error), privacy: .public)")
                }
            }
        }
    }

    /// Reads the content, then checks the pasteboard did not change while reading: a newer
    /// change means the data may belong to it (and bypassed the privacy checks), so it is
    /// dropped; the monitor reports the newer change on its next poll.
    private static func read(_ request: CaptureRequest, logger: Logger) -> CapturedClip? {
        guard let content = request.reader.read(from: request.pasteboard) else { return nil }
        guard request.pasteboard.changeCount == request.changeCount else {
            logger.debug("Pasteboard changed while reading; change dropped")
            return nil
        }
        return CapturedClip(content: content, sourceBundleID: request.sourceBundleID, changeCount: request.changeCount)
    }

    private static func store(
        _ clip: CapturedClip,
        historyLimit: Int,
        in store: ClipStore,
        imageStore: ImageStore?
    ) async throws {
        switch clip.content {
        case let .text(text):
            try await store.insertText(text, sourceBundleID: clip.sourceBundleID, historyLimit: historyLimit)

        case let .image(data, type):
            guard let imageStore else { return }
            let hash = ImageStore.contentHash(of: data)
            if let existing = try await store.item(forContentHash: hash) {
                let paths = [existing.imagePath, existing.thumbnailPath].compactMap { $0 }
                if paths.count == 2, await imageStore.filesExist(paths) {
                    // Same image again: move it to the top without rewriting its files.
                    try await store.touch(id: existing.id)
                    return
                }
                // The files went missing (removed by hand, or a crash): write them again from
                // the data just read; the insert below updates the existing row.
            }
            let image = try await imageStore.ingest(data: data, type: type.rawValue, hash: hash)
            do {
                // Files of rows trimmed by the limit are deleted through `ClipStore`'s handler.
                try await store.insertImage(image, sourceBundleID: clip.sourceBundleID, historyLimit: historyLimit)
            } catch {
                imageStore.deleteFiles(RemovedFiles(paths: [image.imagePath, image.thumbnailPath]))
                throw error
            }
        }
    }

    /// Queues `request` with the history limit in effect when it was captured.
    func submit(_ request: CaptureRequest, historyLimit: Int) {
        continuation.yield(Job(request: request, historyLimit: historyLimit))
    }

    /// Stops accepting changes and waits until the queued ones are stored.
    func finish() async {
        continuation.finish()
        await consumer.value
    }

    /// Stops immediately, dropping changes that are still queued.
    func cancel() {
        continuation.finish()
        consumer.cancel()
    }
}
