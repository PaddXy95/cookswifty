import Foundation
import Logging
import NIOCore
import NIOPosix
import Vapor

/// Process entry point: reads the configuration and runs the Vapor application.
@main
enum Entrypoint {
    /// Configures the application, runs the requested command (`serve` by default) and shuts down.
    ///
    /// A `ConfigError` prints its message and exits with status 1; a failed command (`CommandFailure`, already logged)
    /// also exits with status 1.
    /// - Throws: Errors from detecting the environment or creating the application, and any other error from
    ///   configuring or running the app (logged first).
    static func main() async throws {
        // Vapor's default in production is `notice`, which hides every useful `info` line; a valid `LOG_LEVEL` still wins.
        setenv("LOG_LEVEL", LogLevel.effective(ProcessInfo.processInfo.environment["LOG_LEVEL"]), 1)
        var env = try Environment.detect()
        try LoggingSystem.bootstrap(from: &env)

        let config: AppConfig
        do {
            config = try AppConfig.fromEnvironment(ProcessInfo.processInfo.environment)
        } catch let error as ConfigError {
            FileHandle.standardError.write(Data("\(error.description)\n".utf8))
            exit(1)
        }

        let app = try await Application.make(env)
        do {
            try await configure(app, config: config)
            try await app.execute()
        } catch is CommandFailure {
            try? await app.asyncShutdown()
            exit(1)
        } catch let error as ConfigError {
            FileHandle.standardError.write(Data("\(error.description)\n".utf8))
            try? await app.asyncShutdown()
            exit(1)
        } catch {
            app.logger.report(error: error)
            try? await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }
}

/// A command failed after reporting the reason itself.
struct CommandFailure: Error {}
