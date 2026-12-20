import Fluent
import Foundation
import Vapor

/// The recipe pages: list, random pick (this file grows with the recipe page and the form).
struct RecipesController {
    func register(on routes: any RoutesBuilder) {
        routes.get(use: list)
        routes.get("random", use: random)
        routes.get("recipes", ":id", use: show)
        routes.post("recipes", ":id", "rating", use: rate)
        routes.post("recipes", ":id", "delete", use: delete)
    }

    /// The recipe ID from the path; 404 for anything that is not a UUID.
    func recipeID(_ req: Request) throws -> UUID {
        guard let id = req.parameters.get("id").flatMap(UUID.init(uuidString:)) else { throw Abort(.notFound) }
        return id
    }

    func ratingsBlock(_ req: Request, recipeID: UUID) async throws -> RatingsBlock {
        let userID = try req.currentUser.requireID()
        let all = try await req.ratings.ratings(for: recipeID)
        return RatingsBlock(recipeID: recipeID, mine: all.first { $0.userID == userID }, others: all.filter { $0.userID != userID },
                            texts: req.texts)
    }

    func show(req: Request) async throws -> Response {
        let id = try recipeID(req)
        let recipe = try await req.recipes.find(id)
        let user = try req.currentUser
        let page = RecipePage(nav: try req.nav(.recipes), recipe: recipe, ratings: try await ratingsBlock(req, recipeID: id),
                              canDelete: user.isAdmin || recipe.$createdBy.id == user.id,
                              hasOthers: try await Recipe.query(on: req.db).count() > 1, texts: req.texts)
        return try await HTMLResponse(page).encodeResponse(for: req)
    }

    /// Form of the ratings block.
    struct RatingForm: Content {
        var stars: String?
        var comment: String?
    }

    func rate(req: Request) async throws -> Response {
        let id = try recipeID(req)
        let form = try req.content.decode(RatingForm.self)
        var stars: Int?
        if let raw = form.stars?.trimmingCharacters(in: .whitespaces), !raw.isEmpty {
            guard let value = Int(raw) else { throw Abort(.unprocessableEntity, reason: req.texts.starsInvalid) }
            stars = value
        }
        try await req.ratings.set(recipeID: id, user: try req.currentUser, stars: stars, comment: form.comment)
        if req.isHTMX {
            return try await HTMLResponse(try await ratingsBlock(req, recipeID: id)).encodeResponse(for: req)
        }
        return req.redirect(to: "/recipes/\(id.uuidString)#ratings", redirectType: .normal)
    }

    func delete(req: Request) async throws -> Response {
        let id = try recipeID(req)
        if let image = try await req.recipes.delete(id, by: try req.currentUser) {
            req.application.images.delete(image)
        }
        if req.isHTMX {
            return Response(status: .ok, headers: ["HX-Redirect": "/"])
        }
        return req.redirect(to: "/", redirectType: .normal)
    }

    func list(req: Request) async throws -> Response {
        let query = req.query[String.self, at: "q"]?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        let sort = req.query[String.self, at: "sort"].flatMap(RecipeSort.init(rawValue:)) ?? .newest
        let recipes = try await req.recipes.list(query: query, sort: sort)
        let isEmpty = query == nil ? recipes.isEmpty : try await Recipe.query(on: req.db).count() == 0
        let grid = RecipeGrid(recipes: recipes, query: query, collectionIsEmpty: isEmpty, texts: req.texts)
        if req.isHTMX, req.headers.first(name: "HX-Target") == "recipe-grid" {
            return try await HTMLResponse(grid).encodeResponse(for: req)
        }
        return try await HTMLResponse(RecipesPage(nav: try req.nav(.recipes), grid: grid, sort: sort, texts: req.texts))
            .encodeResponse(for: req)
    }

    func random(req: Request) async throws -> Response {
        let query = req.query[String.self, at: "q"]?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        let excluding = req.query[String.self, at: "not"].flatMap(UUID.init(uuidString:))
        guard let id = try await req.recipes.randomID(query: query, excluding: excluding) else {
            var components = URLComponents()
            components.path = "/"
            if let query { components.queryItems = [URLQueryItem(name: "q", value: query)] }
            return req.redirect(to: components.string ?? "/", redirectType: .normal)
        }
        return req.redirect(to: "/recipes/\(id.uuidString)", redirectType: .normal)
    }
}
