import Crypto
import Foundation
import Logging
import NIOConcurrencyHelpers
import Vapor

/// Cache busting for the static scripts and the stylesheet: links carry a fingerprint of the file content
/// (`/css/app.css?v=…`), which changes exactly when the file changes.
enum AssetVersion {
    /// The files that get a fingerprint, relative to `Public/`.
    static let files = ["css/app.css", "js/htmx.min.js", "js/wakelock.js", "js/form.js", "js/servings.js", "js/busy.js", "js/lightbox.js", "js/loader.js", "js/share.js"]

    private static let configured = NIOLockedValueBox<[String: String]?>(nil)
    private static let detected = fingerprints(publicDirectory: DirectoryConfiguration.detect().publicDirectory)

    /// Fingerprints the files the app serves; a missing file is logged (its link then goes without `?v=`).
    /// - Parameters:
    ///   - publicDirectory: The directory `FileMiddleware` serves, ending in `/`.
    ///   - logger: Logger for the warning about a missing file.
    static func configure(publicDirectory: String, logger: Logger) {
        let found = fingerprints(publicDirectory: publicDirectory)
        for file in files where found[file] == nil {
            logger.warning("Asset fingerprint: \(file) missing in \(publicDirectory); link goes without ?v=")
        }
        configured.withLockedValue { $0 = found }
    }

    /// The path with the file's fingerprint as `?v=` query.
    /// - Parameter path: The absolute path, e.g. `/css/app.css`.
    /// - Returns: The versioned path, or the path itself when the file is unknown.
    static func path(_ path: String) -> String {
        let map = configured.withLockedValue { $0 } ?? detected
        guard let version = map[String(path.dropFirst())] else { return path }
        return "\(path)?v=\(version)"
    }

    /// Fingerprints of the known files that exist.
    /// - Parameter publicDirectory: The directory, ending in `/`.
    /// - Returns: File → first 10 hex characters of the SHA-256.
    static func fingerprints(publicDirectory: String) -> [String: String] {
        var result: [String: String] = [:]
        for file in files {
            if let data = FileManager.default.contents(atPath: publicDirectory + file) {
                result[file] = String(SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined().prefix(10))
            }
        }
        return result
    }
}
