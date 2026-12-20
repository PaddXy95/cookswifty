import Fluent
import CookSwiftyAPI
import Foundation
import OpenAPIVapor
import Vapor

/// Mounts the generated App API under `/api` (paths in the spec start with `/v1/`) and the docs page at `/api`.
/// - Parameter app: The application.
/// - Throws: Errors of the generated handler registration.
func registerAPI(_ app: Application) throws {
    let api = app.grouped(APIErrorMiddleware(), APIContextMiddleware())
    let transport = VaporTransport(routesBuilder: api)
    try APIHandler().registerHandlers(on: transport, serverURL: URL(string: "/api")!,
                                      middlewares: [EmptyBodyMiddleware(), BodyLimitMiddleware(texts: app.texts)])
    app.get("api") { req async throws -> Response in
        try await HTMLResponse(APIDocsPage(texts: req.texts)).encodeResponse(for: req)
    }
}
