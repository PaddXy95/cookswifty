import Fluent
import Foundation
import Vapor

/// The recipe pages: list, random pick (this file grows with the recipe page and the form).
struct RecipesController {
    func register(on routes: any RoutesBuilder) {
        routes.get(use: list)
        routes.get("random", use: random)
        routes.get("recipes", "new", use: newForm)
        routes.on(.POST, "recipes", body: .collect(maxSize: "12mb"), use: create)
        routes.post("recipes", "import-url", use: importURL)
        // The limit runs before the body is collected.
        routes.grouped(ImportUploadLimit()).on(.POST, "recipes", "import-file", body: .collect(maxSize: "200mb"), use: importFile)
        routes.get("imports", ":id", use: importJobPage)
        routes.get("imports", ":id", "status", use: importJobStatus)
        routes.get("recipes", ":id", "edit", use: editForm)
        routes.on(.POST, "recipes", ":id", body: .collect(maxSize: "12mb"), use: update)
        routes.get("recipes", ":id", use: show)
        routes.post("recipes", ":id", "rating", use: rate)
        routes.post("recipes", ":id", "comments", use: addComment)
        routes.post("recipes", ":id", "comments", ":commentID", "delete", use: deleteComment)
        routes.post("recipes", ":id", "delete", use: delete)
        routes.post("recipes", ":id", "share", use: share)
        routes.post("recipes", ":id", "unshare", use: unshare)
    }

    /// The recipe ID from the path; 404 for anything that is not a UUID.
    func recipeID(_ req: Request) throws -> UUID {
        guard let id = req.parameters.get("id").flatMap(UUID.init(uuidString:)) else { throw Abort(.notFound) }
        return id
    }

    func myRatingBlock(_ req: Request, recipeID: UUID, saved: Bool) async throws -> MyRatingBlock {
        let stars = try await req.ratings.stars(recipeID: recipeID, userID: try req.currentUser.requireID())
        return MyRatingBlock(recipeID: recipeID, stars: stars, saved: saved, texts: req.texts)
    }

    func commentsBlock(_ req: Request, recipeID: UUID, saved: Bool) async throws -> CommentsBlock {
        CommentsBlock(recipeID: recipeID, comments: try await req.comments.list(recipeID: recipeID), viewer: try req.currentUser,
                      saved: saved, texts: req.texts)
    }

    func show(req: Request) async throws -> Response {
        let id = try recipeID(req)
        let recipe = try await req.recipes.find(id)
        let user = try req.currentUser
        let rating = try await myRatingBlock(req, recipeID: id, saved: false)
        let page = RecipePage(nav: try await req.nav(.recipes), recipe: recipe, myRating: rating,
                              comments: try await commentsBlock(req, recipeID: id, saved: false),
                              justSaved: req.query[String.self, at: "saved"] == "1",
                              canDelete: RecipeService.canDelete(recipe, by: user), texts: req.texts,
                              shareURL: recipe.shareToken.map { Self.shareURL(req, token: $0) })
        return try await HTMLResponse(page).encodeResponse(for: req)
    }

    /// Form of the star picker; `clear` removes the rating.
    struct RatingForm: Content {
        var stars: String?
        var clear: String?
    }

    func rate(req: Request) async throws -> Response {
        let id = try recipeID(req)
        let form = try req.content.decode(RatingForm.self)
        var stars: Int?
        if form.clear == nil, let raw = form.stars?.trimmingCharacters(in: .whitespaces), !raw.isEmpty {
            guard let value = Int(raw) else { throw Abort(.unprocessableEntity, reason: req.texts.starsInvalid) }
            stars = value
        }
        try await req.ratings.set(recipeID: id, user: try req.currentUser, stars: stars)
        req.logger.debug("Rating set: \(stars.map { "\($0) stars" } ?? "removed") by \(req.actorName)")
        if req.isHTMX {
            return try await HTMLResponse(try await myRatingBlock(req, recipeID: id, saved: true)).encodeResponse(for: req)
        }
        return req.redirect(to: "/recipes/\(id.uuidString)#my-rating", redirectType: .normal)
    }

    /// Form of a new comment.
    struct CommentForm: Content {
        var text: String?
    }

    func addComment(req: Request) async throws -> Response {
        let id = try recipeID(req)
        let form = try req.content.decode(CommentForm.self)
        try await req.comments.add(recipeID: id, user: try req.currentUser, text: form.text ?? "", now: .now)
        req.logger.debug("Comment added by \(req.actorName)")
        if req.isHTMX {
            return try await HTMLResponse(try await commentsBlock(req, recipeID: id, saved: true)).encodeResponse(for: req)
        }
        return req.redirect(to: "/recipes/\(id.uuidString)#comments", redirectType: .normal)
    }

    func deleteComment(req: Request) async throws -> Response {
        let id = try recipeID(req)
        guard let commentID = req.parameters.get("commentID").flatMap(UUID.init(uuidString:)) else { throw Abort(.notFound) }
        try await req.comments.delete(commentID, by: try req.currentUser)
        if req.isHTMX {
            return try await HTMLResponse(try await commentsBlock(req, recipeID: id, saved: false)).encodeResponse(for: req)
        }
        return req.redirect(to: "/recipes/\(id.uuidString)#comments", redirectType: .normal)
    }

    /// The full public address of a shared recipe.
    static func shareURL(_ req: Request, token: String) -> String {
        req.application.appConfig.publicURL.absoluteString.trimmingSuffix("/") + "/s/" + token
    }

    /// `POST /recipes/:id/share`: creates the public link (once) and shows it.
    func share(req: Request) async throws -> Response {
        let id = try recipeID(req)
        let token = try await req.recipes.share(id)
        let recipe = try await req.recipes.find(id)
        req.logger.info("Recipe shared: \"\(recipe.title.logSafe)\" by \(req.actorName)")
        guard req.isHTMX else { return req.redirect(to: "/recipes/\(id.uuidString)", redirectType: .normal) }
        return try await HTMLResponse(SharePanel(recipeID: id, url: Self.shareURL(req, token: token), title: recipe.title, texts: req.texts))
            .encodeResponse(for: req)
    }

    /// `POST /recipes/:id/unshare`: ends the public link.
    func unshare(req: Request) async throws -> Response {
        let id = try recipeID(req)
        try await req.recipes.unshare(id)
        req.logger.info("Sharing ended by \(req.actorName)")
        guard req.isHTMX else { return req.redirect(to: "/recipes/\(id.uuidString)", redirectType: .normal) }
        return Response(status: .ok, body: .init(string: #"<div id="share-panel"></div>"#))
    }

    func delete(req: Request) async throws -> Response {
        let id = try recipeID(req)
        let title = try await req.recipes.find(id).title
        if let image = try await req.recipes.delete(id, by: try req.currentUser) {
            req.application.images.delete(image)
        }
        req.logger.info("Recipe deleted: \"\(title)\" by \(req.actorName)")
        if req.isHTMX {
            return Response(status: .ok, headers: ["HX-Redirect": "/"])
        }
        return req.redirect(to: "/", redirectType: .normal)
    }

    func list(req: Request) async throws -> Response {
        let query = req.query[String.self, at: "q"]?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        let sort = req.query[String.self, at: "sort"].flatMap(RecipeSort.init(rawValue:)) ?? .newest
        let recipes = try await req.recipes.list(query: query, sort: sort, for: try req.currentUser.requireID())
        let isEmpty = query == nil ? recipes.isEmpty : try await Recipe.query(on: req.db).count() == 0
        let grid = RecipeGrid(recipes: recipes, query: query, collectionIsEmpty: isEmpty, texts: req.texts)
        if req.isHTMX, req.headers.first(name: "HX-Target") == "recipe-grid" {
            return try await HTMLResponse(grid).encodeResponse(for: req)
        }
        return try await HTMLResponse(RecipesPage(nav: try await req.nav(.recipes, query: query), grid: grid, sort: sort, texts: req.texts))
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

    func newForm(req: Request) async throws -> Response {
        let from = try? req.query.get(String.self, at: "from")
        if from == "file" { return try await importFilePage(req: req) }
        if from == "url" {
            return try await HTMLResponse(ImportURLPage(nav: try await req.nav(.newRecipe), url: "", error: nil, texts: req.texts))
                .encodeResponse(for: req)
        }
        return try await HTMLResponse(RecipeFormPage(nav: try await req.nav(.newRecipe), values: RecipeForm(), recipe: nil, errors: [], texts: req.texts))
            .encodeResponse(for: req)
    }

    func editForm(req: Request) async throws -> Response {
        let recipe = try await req.recipes.find(try recipeID(req))
        return try await HTMLResponse(RecipeFormPage(nav: try await req.nav(.recipes), values: RecipeForm(recipe: recipe), recipe: recipe,
                                                     errors: [], texts: req.texts)).encodeResponse(for: req)
    }

    func create(req: Request) async throws -> Response {
        let form = try req.content.decode(RecipeForm.self)
        return try await save(req, form: form, recipe: nil)
    }

    func update(req: Request) async throws -> Response {
        let recipe = try await req.recipes.find(try recipeID(req))
        let form = try req.content.decode(RecipeForm.self)
        return try await save(req, form: form, recipe: recipe)
    }

    /// Validates, stores a new image, saves the recipe and only then removes a replaced image; on errors the form comes
    /// back with the values (422) and a just-stored image is removed again.
    private func save(_ req: Request, form: RecipeForm, recipe: Recipe?) async throws -> Response {
        let images = req.application.images
        var newImage: String?
        do {
            let input = try RecipeService.validate(try form.input(texts: req.texts), texts: req.texts)
            if form.hasNewImage, let data = form.image?.data {
                newImage = try images.save(Data(data.readableBytesView), texts: req.texts)
            } else if recipe == nil, let pending = form.pendingImage, !pending.isEmpty {
                newImage = images.claimTemporary(pending)
            }
            let saved: Recipe
            if let recipe {
                let oldImage = recipe.imageFile
                saved = try await req.recipes.update(try recipe.requireID(), with: input)
                if newImage != nil || form.removeImage == "on" {
                    saved.imageFile = newImage
                    try await saved.save(on: req.db)
                    if let oldImage { images.delete(oldImage) }
                }
                req.logger.info("Recipe updated: \"\(saved.title)\" by \(req.actorName)\(newImage != nil ? " (new image)" : "")")
            } else {
                saved = try await req.recipes.create(input, by: try req.currentUser, imageFile: newImage)
                req.logger.info("Recipe created: \"\(saved.title)\" by \(req.actorName)\(newImage != nil ? " with image" : "")")
            }
            return req.redirect(to: "/recipes/\(try saved.requireID().uuidString)?saved=1", redirectType: .normal)
        } catch let error as any AbortError where error.status == .unprocessableEntity || error.status == .payloadTooLarge {
            if let newImage { images.delete(newImage) }
            let page = RecipeFormPage(nav: try await req.nav(recipe == nil ? .newRecipe : .recipes), values: form, recipe: recipe,
                                      errors: [error.reason], texts: req.texts)
            return try await HTMLResponse(status: error.status, page).encodeResponse(for: req)
        }
    }
}

extension String {
    /// The text without one trailing `suffix`.
    func trimmingSuffix(_ suffix: String) -> String {
        hasSuffix(suffix) ? String(dropLast(suffix.count)) : self
    }
}
