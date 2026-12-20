import Vapor

/// Registers all routes.
/// - Parameter app: The application.
/// - Throws: Route registration errors.
func routes(_ app: Application) throws {
    app.get("healthz") { _ in "ok" }
    app.get("version") { _ in AppVersion.current }
}
