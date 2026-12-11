import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Resolves bundle identifiers to user-visible app names and icons, caching the results in
/// memory. Returns `nil` for apps that are not installed.
@MainActor
final class AppNameResolver {
    static let shared = AppNameResolver()

    private var names: [String: String] = [:]
    private var icons: [String: NSImage] = [:]
    private var unresolved: Set<String> = []

    func name(for bundleIdentifier: String) -> String? {
        if let cached = names[bundleIdentifier] { return cached }
        guard let url = applicationURL(for: bundleIdentifier) else { return nil }
        var name = FileManager.default.displayName(atPath: url.path)
        if name.hasSuffix(".app") {
            name = String(name.dropLast(4))
        }
        names[bundleIdentifier] = name
        return name
    }

    func icon(for bundleIdentifier: String) -> NSImage? {
        if let cached = icons[bundleIdentifier] { return cached }
        guard let url = applicationURL(for: bundleIdentifier) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icons[bundleIdentifier] = icon
        return icon
    }

    private func applicationURL(for bundleIdentifier: String) -> URL? {
        if unresolved.contains(bundleIdentifier) { return nil }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            unresolved.insert(bundleIdentifier)
            return nil
        }
        return url
    }
}

/// Loads thumbnails off the main thread and keeps the most recently used ones in memory.
@MainActor
final class ThumbnailCache {
    private let imageStore: ImageStore
    private let cache = NSCache<NSString, NSImage>()

    init(imageStore: ImageStore, countLimit: Int = 60) {
        self.imageStore = imageStore
        cache.countLimit = countLimit
    }

    func cachedImage(for relativePath: String) -> NSImage? {
        cache.object(forKey: relativePath as NSString)
    }

    func image(for relativePath: String) async -> NSImage? {
        if let cached = cachedImage(for: relativePath) { return cached }
        guard let url = imageStore.url(forRelativePath: relativePath) else { return nil }
        let loaded = await Task.detached(priority: .userInitiated) {
            LoadedImage(cgImage: Self.loadImage(at: url))
        }.value
        guard let cgImage = loaded.cgImage else { return nil }
        let image = NSImage(cgImage: cgImage, size: .zero)
        cache.setObject(image, forKey: relativePath as NSString)
        return image
    }

    /// Thumbnails are tiny PNGs; decode them fully here so drawing never touches the disk.
    private nonisolated static func loadImage(at url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    /// Carries a decoded, immutable `CGImage` back to the main actor.
    private struct LoadedImage: @unchecked Sendable {
        let cgImage: CGImage?
    }
}

/// Thumbnail with a placeholder while it loads.
struct ThumbnailView: View {
    static let side: CGFloat = 48

    let relativePath: String?
    let cache: ThumbnailCache?

    @State private var image: NSImage?

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                RoundedRectangle(cornerRadius: 4)
                    .fill(.quaternary)
                Image(systemName: "photo")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: Self.side, height: Self.side)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .accessibilityHidden(true)
        .task(id: relativePath) {
            guard let relativePath, let cache else {
                image = nil
                return
            }
            image = await cache.image(for: relativePath)
        }
    }
}

/// One history entry. Text: up to two lines of preview. Image: thumbnail, dimensions and size.
/// Both show the source app and relative date. Hovering reveals pin and delete buttons; the
/// same actions are in the context menu.
struct HistoryRow: View {
    let item: ClipItem
    let referenceDate: Date
    let thumbnails: ThumbnailCache?
    let onTogglePin: () -> Void
    let onDelete: () -> Void

    @State private var isHovering = false

    @MainActor private static let dateFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.dateTimeStyle = .named
        return formatter
    }()

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Group {
                switch item.kind {
                case .text:
                    textContent
                case .image:
                    imageContent
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityValue(item.isPinned ? Text("Pinned") : Text(verbatim: ""))
            .accessibilityAction(named: Text(pinTitle), onTogglePin)
            .accessibilityAction(named: Text("Delete"), onDelete)

            if isHovering {
                actionButtons
            } else if item.isPinned {
                Image(systemName: "pin.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 3)
        .onHover { isHovering = $0 }
        .contextMenu {
            Button(pinTitle, action: onTogglePin)
            Button(String(localized: "Delete"), action: onDelete)
        }
    }

    private var textContent: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.displayPreview)
                .lineLimit(2)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            secondaryText(sourceAndDate)
        }
    }

    private var imageContent: some View {
        HStack(spacing: 8) {
            ThumbnailView(relativePath: item.thumbnailPath, cache: thumbnails)
            VStack(alignment: .leading, spacing: 2) {
                Text(imageTitle)
                    .lineLimit(1)
                if let imageDetails {
                    secondaryText(imageDetails)
                }
                secondaryText(sourceAndDate)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func secondaryText(_ string: String) -> some View {
        Text(string)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }

    private var pinTitle: String {
        item.isPinned ? String(localized: "Unpin") : String(localized: "Pin")
    }

    private var actionButtons: some View {
        HStack(spacing: 2) {
            Button(action: onTogglePin) {
                Image(systemName: item.isPinned ? "pin.slash" : "pin")
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .help(pinTitle)
            .accessibilityLabel(pinTitle)

            Button(action: onDelete) {
                Image(systemName: "trash")
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .help(String(localized: "Delete"))
            .accessibilityLabel(String(localized: "Delete"))
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
    }

    /// Localized type name, e.g. "PNG image".
    private var imageTitle: String {
        item.imageType.flatMap { UTType($0)?.localizedDescription } ?? String(localized: "Image")
    }

    /// "1920 × 1080 px · 1.2 MB"
    private var imageDetails: String? {
        var parts: [String] = []
        if let width = item.pixelWidth, let height = item.pixelHeight {
            parts.append(String(localized: "\(width) × \(height) px"))
        }
        if let byteSize = item.byteSize {
            parts.append(ByteCountFormatter.string(fromByteCount: byteSize, countStyle: .file))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var sourceAndDate: String {
        // Timestamps can be a few milliseconds ahead of the reference; never show "in 0 sec".
        let date = min(item.updatedAt, referenceDate)
        let relative = Self.dateFormatter.localizedString(for: date, relativeTo: referenceDate)
        guard let bundleID = item.sourceBundleID,
              let appName = AppNameResolver.shared.name(for: bundleID)
        else { return relative }
        return "\(appName) · \(relative)"
    }
}
