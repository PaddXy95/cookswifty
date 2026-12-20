import CookSwiftyAPI
import Fluent
import Foundation
import OpenAPIRuntime
import Vapor

extension APIHandler {
    /// `POST /api/v1/recipes`.
    func createRecipe(_ input: Operations.createRecipe.Input) async throws -> Operations.createRecipe.Output {
        let user = try APIContext.requireUser()
        let req = try APIContext.request()
        guard case .json(let body) = input.body else { throw APIError.invalidInput(req.texts.badRequest, status: .badRequest) }
        let valid = try RecipeService.validate(Self.recipeInput(body), texts: req.texts)
        let image = body.pendingImage.flatMap { req.application.images.claimTemporary($0) }
        let recipe: Recipe
        do {
            recipe = try await req.recipes.create(valid, by: user, imageFile: image)
        } catch {
            if let image { req.application.images.delete(image) }
            throw error
        }
        req.logger.info("Recipe created: \"\(recipe.title.logSafe)\" by \(user.displayName) (app)")
        let detail = try await req.recipes.detail(try recipe.requireID(), viewer: user)
        return .created(.init(body: .json(try Self.recipe(detail, viewer: user))))
    }

    /// `PUT /api/v1/recipes/{id}`.
    func updateRecipe(_ input: Operations.updateRecipe.Input) async throws -> Operations.updateRecipe.Output {
        let user = try APIContext.requireUser()
        let req = try APIContext.request()
        guard case .json(let body) = input.body else { throw APIError.invalidInput(req.texts.badRequest, status: .badRequest) }
        let id = try Self.recipeID(input.path.id, texts: req.texts)
        let saved = try await req.recipes.update(id, with: Self.recipeInput(body))
        req.logger.info("Recipe updated: \"\(saved.title.logSafe)\" by \(user.displayName) (app)")
        return .ok(.init(body: .json(try Self.recipe(try await req.recipes.detail(id, viewer: user), viewer: user))))
    }

    /// `DELETE /api/v1/recipes/{id}`: creator or admin.
    func deleteRecipe(_ input: Operations.deleteRecipe.Input) async throws -> Operations.deleteRecipe.Output {
        let user = try APIContext.requireUser()
        let req = try APIContext.request()
        let id = try Self.recipeID(input.path.id, texts: req.texts)
        let title = try await req.recipes.find(id).title
        if let image = try await req.recipes.delete(id, by: user) { req.application.images.delete(image) }
        req.logger.info("Recipe deleted: \"\(title.logSafe)\" by \(user.displayName) (app)")
        return .noContent(.init())
    }

    /// `PUT /api/v1/recipes/{id}/image`: the old file goes only after the recipe is saved.
    func putRecipeImage(_ input: Operations.putRecipeImage.Input) async throws -> Operations.putRecipeImage.Output {
        _ = try APIContext.requireUser()
        let req = try APIContext.request()
        let recipe = try await req.recipes.find(try Self.recipeID(input.path.id, texts: req.texts))
        guard case .binary(let body) = input.body else { throw APIError.invalidInput(req.texts.badRequest, status: .badRequest) }
        let data = try await Data(collecting: body, upTo: BodyLimitMiddleware.limits["putRecipeImage"] ?? ImageStore.maxBytes)
        let images = req.application.images
        let new = try images.save(data, texts: req.texts)
        let old = recipe.imageFile
        recipe.imageFile = new
        do {
            try await recipe.save(on: req.db)
        } catch {
            images.delete(new)
            throw error
        }
        if let old { images.delete(old) }
        return .noContent(.init())
    }

    /// `DELETE /api/v1/recipes/{id}/image`.
    func deleteRecipeImage(_ input: Operations.deleteRecipeImage.Input) async throws -> Operations.deleteRecipeImage.Output {
        _ = try APIContext.requireUser()
        let req = try APIContext.request()
        let recipe = try await req.recipes.find(try Self.recipeID(input.path.id, texts: req.texts))
        if let old = recipe.imageFile {
            recipe.imageFile = nil
            try await recipe.save(on: req.db)
            req.application.images.delete(old)
        }
        return .noContent(.init())
    }

    /// `PUT /api/v1/recipes/{id}/rating`: no `stars` removes the rating.
    func setRating(_ input: Operations.setRating.Input) async throws -> Operations.setRating.Output {
        let user = try APIContext.requireUser()
        let req = try APIContext.request()
        guard case .json(let body) = input.body else { throw APIError.invalidInput(req.texts.badRequest, status: .badRequest) }
        let id = try Self.recipeID(input.path.id, texts: req.texts)
        try await req.ratings.set(recipeID: id, user: user, stars: body.stars)
        return .ok(.init(body: .json(.init(stars: try await req.ratings.stars(recipeID: id, userID: try user.requireID())))))
    }

    /// `POST /api/v1/recipes/{id}/comments`.
    func addComment(_ input: Operations.addComment.Input) async throws -> Operations.addComment.Output {
        let user = try APIContext.requireUser()
        let req = try APIContext.request()
        guard case .json(let body) = input.body else { throw APIError.invalidInput(req.texts.badRequest, status: .badRequest) }
        let comment = try await req.comments.add(recipeID: try Self.recipeID(input.path.id, texts: req.texts), user: user,
                                                 text: body.text, now: .now)
        return .created(.init(body: .json(.init(id: comment.id.uuidString,
                                                author: .init(id: comment.userID.uuidString, displayName: comment.displayName),
                                                text: comment.text, createdAt: comment.createdAt, canDelete: true))))
    }

    /// `DELETE /api/v1/recipes/{id}/comments/{commentID}`: a comment of another recipe is unknown (404).
    func deleteComment(_ input: Operations.deleteComment.Input) async throws -> Operations.deleteComment.Output {
        let user = try APIContext.requireUser()
        let req = try APIContext.request()
        let recipeID = try Self.recipeID(input.path.id, texts: req.texts)
        guard let commentID = UUID(uuidString: input.path.commentID),
              let comment = try await RecipeComment.find(commentID, on: req.db), comment.$recipe.id == recipeID else {
            throw APIError.notFound(req.texts)
        }
        try await req.comments.delete(commentID, by: user)
        return .noContent(.init())
    }

    /// The app's recipe input as the service's input.
    static func recipeInput(_ body: Components.Schemas.RecipeInput) -> RecipeInput {
        RecipeInput(title: body.title, description: body.description, servings: body.servings, prepMinutes: body.prepMinutes,
                    cookMinutes: body.cookMinutes, totalMinutes: body.totalMinutes, sourceURL: body.source,
                    ingredients: (body.ingredients ?? []).map { RecipeItem(text: $0.text, isHeading: $0.isHeading) },
                    instructions: (body.instructions ?? []).map { RecipeItem(text: $0.text, isHeading: $0.isHeading) })
    }
}
