import Foundation

/// Single source of truth for on-disk locations.
enum AppPaths {
    static let bundleIdentifier = "com.puniker.bettercopypaste"

    /// `~/Library/Application Support/com.puniker.bettercopypaste/`, shared by the database and
    /// the image files. Created if missing.
    static func supportDirectory(fileManager: FileManager = .default) throws -> URL {
        let base = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let directory = base.appendingPathComponent(bundleIdentifier, isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    /// Same location as `supportDirectory()`, computed without touching the disk.
    static var supportDirectoryURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent(bundleIdentifier, isDirectory: true)
    }

    /// Location of the history database.
    static func databaseURL(fileManager: FileManager = .default) throws -> URL {
        try supportDirectory(fileManager: fileManager)
            .appendingPathComponent("history.sqlite", isDirectory: false)
    }
}
