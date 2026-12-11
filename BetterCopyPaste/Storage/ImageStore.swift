import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import os

/// Files and metadata of an image written by `ImageStore`, ready to be inserted in `ClipStore`.
struct StoredImage: Equatable, Sendable {
    let hash: String
    /// Relative to the store's base directory.
    let imagePath: String
    /// Relative to the store's base directory.
    let thumbnailPath: String
    let byteSize: Int64
    let pixelWidth: Int
    let pixelHeight: Int
    /// Uniform type identifier of the original data.
    let type: String
}

enum ImageStoreError: Error {
    /// The data could not be decoded as an image.
    case notAnImage
    case thumbnailFailed
    /// A stored path points outside the base directory.
    case invalidPath(String)
}

/// Stores captured images as files: the original bytes in `images/` and a small PNG thumbnail
/// in `thumbs/`, both named after the content hash. Paths handed out are relative to
/// `baseDirectory`.
///
/// `@unchecked Sendable` is sound because the configuration is immutable and the file
/// manager is only used on the private serial `queue`; all disk I/O and image work happen there.
final class ImageStore: @unchecked Sendable {
    /// Thumbnails are shown at 48 pt; 2x for Retina.
    static let thumbnailMaxPixelSize = 96
    static let imagesFolder = "images"
    static let thumbnailsFolder = "thumbs"

    let baseDirectory: URL

    private let queue = DispatchQueue(label: "com.puniker.bettercopypaste.images", qos: .utility)
    private let fileManager = FileManager()
    private let logger = Logger(subsystem: AppPaths.bundleIdentifier, category: "ImageStore")

    init(baseDirectory: URL) {
        self.baseDirectory = baseDirectory.standardizedFileURL
    }

    /// Same hash `ClipStore` stores for images.
    static func contentHash(of data: Data) -> String {
        ClipStore.contentHash(kind: .image, data: data)
    }

    /// Absolute URL for a stored relative path, or `nil` if it would escape the base directory.
    func url(forRelativePath path: String) -> URL? {
        let url = baseDirectory.appendingPathComponent(path).standardizedFileURL
        guard url.path.hasPrefix(baseDirectory.path + "/") else { return nil }
        return url
    }

    // MARK: Ingest

    /// Validates `data` as an image, writes it and its thumbnail, and returns the metadata.
    /// Throws `ImageStoreError.notAnImage` if the data cannot be decoded. Pass `hash` if it was
    /// already computed.
    func ingest(data: Data, type: String, hash: String? = nil) async throws -> StoredImage {
        try await perform { store in
            try store.ingestOnQueue(data: data, type: type, hash: hash ?? Self.contentHash(of: data))
        }
    }

    private func ingestOnQueue(data: Data, type: String, hash: String) throws -> StoredImage {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions),
              CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, sourceOptions) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { throw ImageStoreError.notAnImage }

        // EXIF orientations 5-8 rotate by 90°: report the dimensions as displayed.
        let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        let isRotated = (5...8).contains(orientation)

        let thumbnailOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: Self.thumbnailMaxPixelSize,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: false,
        ] as CFDictionary
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions),
              let thumbnailData = Self.pngData(from: thumbnail)
        else { throw ImageStoreError.thumbnailFailed }

        let fileExtension = UTType(type)?.preferredFilenameExtension ?? "img"
        let imagePath = "\(Self.imagesFolder)/\(hash).\(fileExtension)"
        let thumbnailPath = "\(Self.thumbnailsFolder)/\(hash).png"
        let imageURL = try resolvedURL(imagePath)
        let thumbnailURL = try resolvedURL(thumbnailPath)

        try fileManager.createDirectory(at: imageURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fileManager.createDirectory(at: thumbnailURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: imageURL, options: .atomic)
        do {
            try thumbnailData.write(to: thumbnailURL, options: .atomic)
        } catch {
            try? fileManager.removeItem(at: imageURL)
            throw error
        }

        return StoredImage(
            hash: hash,
            imagePath: imagePath,
            thumbnailPath: thumbnailPath,
            byteSize: Int64(data.count),
            pixelWidth: isRotated ? height : width,
            pixelHeight: isRotated ? width : height,
            type: type
        )
    }

    private static func pngData(from image: CGImage) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    // MARK: Reading

    /// Original bytes of a stored image, read off the main thread.
    func readData(relativePath: String) async throws -> Data {
        try await perform { store in
            try Data(contentsOf: store.resolvedURL(relativePath))
        }
    }

    /// Whether every file exists. Checked on the store's queue, so after queued writes and
    /// deletions.
    func filesExist(_ relativePaths: [String]) async -> Bool {
        let exist = try? await perform { store in
            relativePaths.allSatisfy { path in
                guard let url = store.url(forRelativePath: path) else { return false }
                return store.fileManager.fileExists(atPath: url.path)
            }
        }
        return exist ?? false
    }

    // MARK: Deleting

    /// Deletes the given files in the background. Missing files are ignored.
    func deleteFiles(_ removed: RemovedFiles) {
        guard !removed.isEmpty else { return }
        queue.async { [self] in
            for path in removed.paths {
                guard let url = url(forRelativePath: path) else {
                    logger.error("Refusing to delete path outside the store: \(path, privacy: .public)")
                    continue
                }
                try? fileManager.removeItem(at: url)
            }
        }
    }

    /// Deletes files in `images/` and `thumbs/` that the database does not reference.
    /// Files modified at or after `modifiedBefore` are kept, so images written while the known
    /// paths were being collected are never removed.
    func sweepOrphans(knownPaths: Set<String>, modifiedBefore: Date = Date()) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.async { [self] in
                var removed = 0
                for folder in [Self.imagesFolder, Self.thumbnailsFolder] {
                    let directory = baseDirectory.appendingPathComponent(folder, isDirectory: true)
                    let files = (try? fileManager.contentsOfDirectory(
                        at: directory,
                        includingPropertiesForKeys: [.contentModificationDateKey],
                        options: [.skipsHiddenFiles]
                    )) ?? []
                    for file in files where !knownPaths.contains("\(folder)/\(file.lastPathComponent)") {
                        let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?
                            .contentModificationDate ?? .distantPast
                        guard modified < modifiedBefore else { continue }
                        if (try? fileManager.removeItem(at: file)) != nil {
                            removed += 1
                        }
                    }
                }
                if removed > 0 {
                    logger.info("Removed \(removed, privacy: .public) orphaned image files")
                }
                continuation.resume()
            }
        }
    }

    /// Waits until previously queued work (such as `deleteFiles`) has finished.
    func flush() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.async { continuation.resume() }
        }
    }

    // MARK: Helpers

    private func resolvedURL(_ relativePath: String) throws -> URL {
        guard let url = url(forRelativePath: relativePath) else {
            throw ImageStoreError.invalidPath(relativePath)
        }
        return url
    }

    private func perform<T: Sendable>(_ work: @escaping @Sendable (ImageStore) throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result { try work(self) })
            }
        }
    }
}
