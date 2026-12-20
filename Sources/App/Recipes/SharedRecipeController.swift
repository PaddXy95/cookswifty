import Foundation
import Vapor

/// The public, read-only page of a shared recipe (`/s/<key>`) and its image; no sign-in, never indexed.
struct SharedRecipeController {
    func register(on app: Application) {
        app.get("s", ":token", use: page)
        app.get("s", ":token", "image", use: image)
    }

    func page(req: Request) async throws -> Response {
        let token = try req.parameters.require("token")
        let recipe = try await req.recipes.shared(token: token)
        let page = RecipePage(nav: nil, recipe: recipe, myRating: nil, comments: nil, justSaved: false, canDelete: false,
                              texts: req.texts, publicToken: token)
        let response = try await HTMLResponse(page).encodeResponse(for: req)
        response.headers.replaceOrAdd(name: "X-Robots-Tag", value: "noindex")
        return response
    }

    func image(req: Request) async throws -> Response {
        let recipe = try await req.recipes.shared(token: try req.parameters.require("token"))
        guard let file = recipe.imageFile, let url = req.application.images.url(file),
              let data = FileManager.default.contents(atPath: url.path),
              let type = ImageKind.mediaType(forExtension: url.pathExtension) else { throw Abort(.notFound) }
        var headers = HTTPHeaders()
        headers.contentType = type
        headers.replaceOrAdd(name: .cacheControl, value: "private, max-age=3600")
        headers.replaceOrAdd(name: "X-Robots-Tag", value: "noindex")
        return Response(status: .ok, headers: headers, body: .init(data: data))
    }
}
