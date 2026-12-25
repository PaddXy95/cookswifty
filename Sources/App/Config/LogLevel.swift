import Foundation
import Logging

/// The log level from `LOG_LEVEL`.
enum LogLevel {
    /// A usable level name: `LOG_LEVEL` in any case, else `info`. An empty or misspelled value counts as not set: Vapor
    /// would silently fall back to `notice` in production, which hides everything but „Server started“.
    /// - Parameter value: The raw environment value.
    /// - Returns: A name Vapor understands.
    static func effective(_ value: String?) -> String {
        let name = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return Logger.Level(rawValue: name)?.rawValue ?? Logger.Level.info.rawValue
    }
}
