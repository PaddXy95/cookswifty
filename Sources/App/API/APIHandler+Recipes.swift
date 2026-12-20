import CookSwiftyAPI
import Fluent
import Foundation
import OpenAPIRuntime
import Vapor

extension APIHandler {
    /// `GET /api/v1/recipes`: one page of `RecipeService.list`; the cursor is the position in the sorted list.
    func listRecipes(_ input: Operations.listRecipes.Input) async throws -> Operations.listRecipes.Output {
        let user = try APIContext.requireUser()
        let req = try APIContext.request()
        let limit = input.query.limit ?? 50
        guard (1...100).contains(limit) else { throw APIError.invalidInput(req.texts.badRequest, status: .badRequest) }
        let offset = try input.query.cursor.map { try Self.offset(fromCursor: $0, texts: req.texts) } ?? 0
        let sort = RecipeSort(rawValue: input.query.sort?.rawValue ?? "newest") ?? .newest
        let all = try await req.recipes.list(query: input.query.q, sort: sort, for: try user.requireID())
        let page = all.dropFirst(offset).prefix(limit)
        let next = offset + page.count < all.count ? Self.cursor(forOffset: offset + page.count) : nil
        let items = page.map { summary in
            Components.Schemas.RecipeSummary(id: summary.id.uuidString, title: summary.title,
                                             imagePath: summary.imageFile.map { Self.imagePath(recipeID: summary.id, file: $0) },
                                             myStars: summary.myStars, minutes: summary.minutes, servings: summary.servings,
                                             createdAt: summary.createdAt)
        }
        return .ok(.init(body: .json(.init(items: Array(items), nextCursor: next))))
    }

    /// `GET /api/v1/recipes/random`.
    func getRandomRecipe(_ input: Operations.getRandomRecipe.Input) async throws -> Operations.getRandomRecipe.Output {
        _ = try APIContext.requireUser()
        let req = try APIContext.request()
        guard let id = try await req.recipes.randomID(query: input.query.q, excluding: nil) else { throw APIError.notFound(req.texts) }
        return .ok(.init(body: .json(.init(id: id.uuidString))))
    }

    /// `GET /api/v1/recipes/{id}`.
    func getRecipe(_ input: Operations.getRecipe.Input) async throws -> Operations.getRecipe.Output {
        let user = try APIContext.requireUser()
        let req = try APIContext.request()
        let detail = try await req.recipes.detail(try Self.recipeID(input.path.id, texts: req.texts), viewer: user)
        return .ok(.init(body: .json(try Self.recipe(detail, viewer: user))))
    }

    /// `GET /api/v1/recipes/{id}/image`: the file with its real type; the global middleware adds `nosniff`.
    func getRecipeImage(_ input: Operations.getRecipeImage.Input) async throws -> Operations.getRecipeImage.Output {
        _ = try APIContext.requireUser()
        let req = try APIContext.request()
        let recipe = try await req.recipes.find(try Self.recipeID(input.path.id, texts: req.texts))
        guard let file = recipe.imageFile, let url = req.application.images.url(file),
              let data = FileManager.default.contents(atPath: url.path) else { throw APIError.notFound(req.texts) }
        let body = HTTPBody(data)
        let headers = Operations.getRecipeImage.Output.Ok.Headers(Cache_hyphen_Control: "private, max-age=31536000, immutable")
        switch url.pathExtension {
        case "png": return .ok(.init(headers: headers, body: .png(body)))
        case "webp": return .ok(.init(headers: headers, body: .image_webp(body)))
        default: return .ok(.init(headers: headers, body: .jpeg(body)))
        }
    }

    // MARK: Helpers shared by the recipe operations

    /// A recipe ID from the path; anything that is not a UUID is an unknown recipe.
    static func recipeID(_ raw: String, texts: Texts) throws -> UUID {
        guard let id = UUID(uuidString: raw) else { throw APIError.notFound(texts) }
        return id
    }

    /// The image address of a recipe; the file name changes when the image is replaced, so caches stay correct.
    static func imagePath(recipeID: UUID, file: String) -> String {
        "/api/v1/recipes/\(recipeID.uuidString)/image?v=" + (file.split(separator: ".").first.map(String.init) ?? file)
    }

    static func cursor(forOffset offset: Int) -> String {
        base64URL(Data("o:\(offset)".utf8))
    }

    static func offset(fromCursor cursor: String, texts: Texts) throws -> Int {
        var padded = cursor.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while padded.count % 4 != 0 { padded += "=" }
        guard let data = Data(base64Encoded: padded), let text = String(data: data, encoding: .utf8), text.hasPrefix("o:"),
              let offset = Int(text.dropFirst(2)), offset >= 0 else {
            throw APIError.invalidInput(texts.badRequest, status: .badRequest)
        }
        return offset
    }

    /// The API form of a recipe page.
    static func recipe(_ detail: RecipeDetail, viewer: User) throws -> Components.Schemas.Recipe {
        let recipe = detail.recipe
        let id = try recipe.requireID()
        let comments = detail.comments.map { comment in
            Components.Schemas.Comment(id: comment.id.uuidString,
                                       author: .init(id: comment.userID.uuidString, displayName: comment.displayName),
                                       text: comment.text, createdAt: comment.createdAt,
                                       canDelete: viewer.isAdmin || comment.userID == viewer.id)
        }
        return .init(id: id.uuidString, title: recipe.title, description: recipe.descriptionText, servings: recipe.servings,
                     prepMinutes: recipe.prepMinutes, cookMinutes: recipe.cookMinutes, totalMinutes: recipe.totalMinutes,
                     source: recipe.sourceURL, sourceLink: RecipeService.webAddress(recipe.sourceURL)?.absoluteString,
                     ingredients: recipe.ingredients.map { .init(text: $0.text, isHeading: $0.isHeading) },
                     instructions: recipe.instructions.map { .init(text: $0.text, isHeading: $0.isHeading) },
                     imagePath: recipe.imageFile.map { imagePath(recipeID: id, file: $0) },
                     createdBy: try detail.creator.map { .init(id: try $0.requireID().uuidString, displayName: $0.displayName) },
                     createdAt: recipe.createdAt, updatedAt: recipe.updatedAt ?? recipe.createdAt, myStars: detail.myStars,
                     comments: comments, canDelete: detail.canDelete)
    }
}
