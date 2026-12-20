import Fluent
import Vapor

/// Registers all routes.
/// - Parameter app: The application.
/// - Throws: Route registration errors.
func routes(_ app: Application) throws {
    app.get("healthz") { _ in "ok" }
    app.get("version") { _ in AppVersion.current }
    AuthController().register(on: app)
    DevLoginController().register(on: app)
    ImageController().register(on: app.protected)
    RecipesController().register(on: app.protected)
    AccountController().register(on: app.protected)
    AdminUsersController().register(on: app.protected)
    APIAuthorizeController().register(on: app)
    SharedRecipeController().register(on: app)
    try registerAPI(app)
}

extension Application {
    /// Routes that need a signed-in user; others are sent to `/login`.
    var protected: any RoutesBuilder { grouped(User.sessionAuthenticator(), AuthRedirectMiddleware()) }
}
