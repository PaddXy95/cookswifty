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
    app.middleware.use(FrameDenyMiddleware())
    app.middleware.use(HTMLErrorMiddleware())
    app.middleware.use(FileMiddleware(publicDirectory: app.directory.publicDirectory))
    AssetVersion.configure(publicDirectory: app.directory.publicDirectory, logger: app.logger)
    app.middleware.use(OriginCheckMiddleware(allowedOrigin: config.publicOrigin))

    app.http.server.configuration.hostname = config.host
    app.http.server.configuration.port = config.port

    if config.databasePath == ":memory:" {
        app.databases.use(.sqlite(.memory), as: .sqlite)
    } else {
        app.databases.use(.sqlite(.file(config.databasePath)), as: .sqlite)
    }

    // Append new migrations at the end; never reorder or edit released ones.

    try routes(app)
    try await app.autoMigrate()
}
