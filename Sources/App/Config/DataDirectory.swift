import Foundation

/// Creates the data folder if needed and fails with a hint instead of an SQLite crash when it is not writable
/// (typically a bind mount owned by another user).
/// - Parameters:
///   - databasePath: The SQLite file path (`:memory:` skips the database folder).
///   - dataDirectory: The folder for images and the key.
/// - Throws: `ConfigError.invalid` when a folder is not writable.
func checkDataDirectory(databasePath: String, dataDirectory: String) throws {
    var folders = [dataDirectory]
    if databasePath != ":memory:" { folders.append(URL(fileURLWithPath: databasePath).deletingLastPathComponent().path) }
    for folder in folders {
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        guard !FileManager.default.isWritableFile(atPath: folder) else { continue }
        throw ConfigError.invalid(
            "No write access to \(folder) (running as UID \(getuid())). Give the folder to the app user, e.g. "
                + "`sudo chown -R \(getuid()):\(getgid()) <folder>`, or use a Docker volume."
        )
    }
}
