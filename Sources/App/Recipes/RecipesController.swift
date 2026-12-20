import Fluent
import Foundation
import Vapor

/// The recipe pages: list, random pick (this file grows with the recipe page and the form).
struct RecipesController {
    func register(on routes: any RoutesBuilder) {
        routes.get(use: list)
        routes.get("random", use: random)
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
