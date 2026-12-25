import Fluent
import FluentSQLiteDriver
import Foundation
import OIDCKit
import Vapor

/// Wires the application: configuration, OIDC, database, migrations and routes.
/// - Parameters:
///   - app: The application.
///   - config: The configuration.
///   - oidcProvider: A provider stand-in (tests); `nil` uses `LiveOIDCProvider`.
/// - Throws: `ConfigError` for an unusable data folder or key, and database errors.
func configure(_ app: Application, config: AppConfig, oidcProvider: (any OIDCProvider)? = nil) async throws {
    app.appConfig = config
    do {
        try checkDataDirectory(databasePath: config.databasePath, dataDirectory: config.dataDirectory)
        let key = try TokenKeyLoader.load(key: config.tokenKey, file: config.tokenKeyFile,
                                          defaultFile: config.tokenKeyDefaultFile, logger: app.logger)
        app.tokenCipher = TokenCipher(key: key)
    } catch let error as TokenKeyError {
        throw ConfigError.invalid(error.message)
    }
    app.oidcProvider = oidcProvider ?? LiveOIDCProvider(config: config.oidc, transport: VaporOIDCTransport(client: app.client),
                                                        logger: app.logger)

    app.middleware = Middlewares()
    app.middleware.use(RouteLoggingMiddleware(logLevel: .debug))
    app.middleware.use(FrameDenyMiddleware())
    app.middleware.use(HTMLErrorMiddleware())
    app.middleware.use(FileMiddleware(publicDirectory: app.directory.publicDirectory))
    AssetVersion.configure(publicDirectory: app.directory.publicDirectory, logger: app.logger)
    app.middleware.use(OriginCheckMiddleware(allowedOrigin: config.publicOrigin))
    app.sessions.use { _ in HashedSessionDriver() }
    app.sessions.configuration = .init(cookieName: "cookswifty_session") { id in
        .init(string: id.string, expires: Date(timeIntervalSinceNow: WebSession.idleLifetime), maxAge: Int(WebSession.idleLifetime),
              isSecure: config.sessionCookieSecure, isHTTPOnly: true, sameSite: .lax)
    }
    app.middleware.use(app.sessions.middleware)
    _ = app.accountLock

    app.http.server.configuration.hostname = DevLoginController.listenHost(environment: app.environment, config: config)
    app.http.server.configuration.port = config.port

    if config.databasePath == ":memory:" {
        app.databases.use(.sqlite(.memory), as: .sqlite)
    } else {
        app.databases.use(.sqlite(.file(config.databasePath)), as: .sqlite)
    }

    // Append new migrations at the end; never reorder or edit released ones.
    app.migrations.add(CreateUser())
    app.migrations.add(CreateWebSession())
    app.migrations.add(CreateRecipes())
    app.migrations.add(CreateRecipeComments())
    app.migrations.add(CreateAPITokens())
    app.migrations.add(AddRecipeShareToken())

    app.asyncCommands.use(CheckConfigCommand(), as: "check-config")
    _ = app.oidcUsedStates
    let importClient = AHCGetter.makeClient()
    app.lifecycle.use(HTTPClientShutdown(client: importClient))
    app.fetcher = SafeFetcher(resolver: SystemHostResolver(), getter: AHCGetter(client: importClient))
    app.images = ImageStore(directory: URL(fileURLWithPath: config.dataDirectory).appendingPathComponent("images"))

    try routes(app)
    try await app.autoMigrate()

    if app.environment != .testing && servesHTTP(arguments: CommandLine.arguments) {
        app.logger.info("CookSwifty \(AppVersion.current.label) starting at \(config.publicURL.absoluteString) (language \(config.language.rawValue), sign-in \(config.oidc.displayName) at \(config.oidc.issuer), data in \(config.dataDirectory), log level \(app.logger.logLevel))")
        if !config.adminSubjects.isEmpty {
            app.logger.info("ADMIN_SUBJECTS: \(config.adminSubjects.count) subject(s) are always admins")
        }
        startSessionCleanup(app)
        startPendingImageCleanup(app)
    }
}

/// Whether the process runs `serve` (Vapor's default command when none is given).
/// - Parameter arguments: The process arguments.
/// - Returns: `true` for `serve` or no command.
func servesHTTP(arguments: [String]) -> Bool {
    guard let command = arguments.dropFirst().first else { return true }
    return command == "serve" || command.hasPrefix("-")
}

/// Deletes idle sessions now and every 24 hours while the server runs.
/// - Parameter app: The application.
func startSessionCleanup(_ app: Application) {
    let db = app.db
    let logger = app.logger
    let task = Task {
        while !Task.isCancelled {
            await runDailyCleanup(db: db, logger: logger)
            try? await Task.sleep(for: .seconds(86_400))
        }
    }
    app.lifecycle.use(TaskCancellation(task: task))
}

/// One daily cleanup; it always logs its result, so the log shows that it ran.
func runDailyCleanup(db: any Database, logger: Logger) async {
    do {
        let sessions = try await WebSession.deleteIdle(on: db)
        let tokens = try await APITokenService(db: db, texts: .en).deleteExpired()
        logger.info("Daily cleanup: removed \(sessions) idle sessions and \(tokens) expired device tokens")
    } catch {
        logger.warning("Daily cleanup failed: \(error)")
    }
}

/// Deletes pending URL-import images older than an hour, now and every hour while the server runs.
/// - Parameter app: The application.
func startPendingImageCleanup(_ app: Application) {
    let images = app.images
    let logger = app.logger
    let task = Task {
        while !Task.isCancelled {
            runPendingImageCleanup(images: images, now: .now, logger: logger)
            try? await Task.sleep(for: .seconds(3_600))
        }
    }
    app.lifecycle.use(TaskCancellation(task: task))
}

/// One hourly image cleanup; logs only when it removed something.
func runPendingImageCleanup(images: ImageStore, now: Date, logger: Logger) {
    let removed = images.deleteTemporary(olderThan: 3_600, now: now)
    if removed > 0 { logger.info("Image cleanup: removed \(removed) unused import image\(removed == 1 ? "" : "s")") }
}

/// Cancels a background task on shutdown.
struct TaskCancellation: LifecycleHandler {
    let task: Task<Void, Never>
    func shutdown(_ application: Application) { task.cancel() }
}
