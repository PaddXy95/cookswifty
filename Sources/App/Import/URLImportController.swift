import Foundation
import Vapor

extension RecipesController {
    struct ImportURLForm: Content {
        var url: String
    }

    /// `POST /recipes/import-url`: loads the page, reads its first schema.org recipe and shows it in the recipe form
    /// with a pending image; nothing is saved here. Errors come back on the address page (422).
    func importURL(req: Request) async throws -> Response {
        let texts = req.texts
        let raw = (try? req.content.decode(ImportURLForm.self).url)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let address = raw.contains("://") || raw.isEmpty ? raw : "https://\(raw)"
        func failure(_ message: String) async throws -> Response {
            try await HTMLResponse(status: .unprocessableEntity,
                                   ImportURLPage(nav: try await req.nav(.newRecipe), url: raw, error: message, texts: texts))
                .encodeResponse(for: req)
        }
        guard let url = URL(string: address), let host = url.host, !host.isEmpty else { return try await failure(texts.addressInvalid) }

        let page: (finalURL: URL, response: FetchResponse)
        do {
            page = try await req.application.fetcher.fetch(url, maxBytes: 5 * 1_024 * 1_024)
        } catch let error as FetchError {
            req.logger.warning("URL import failed for \(host): \(error)")
            switch error {
            case .invalidURL: return try await failure(texts.addressInvalid)
            case .blockedAddress: return try await failure(texts.addressNotAllowed)
            case .tooLarge: return try await failure(texts.pageTooLarge)
            case .httpStatus, .unreachable, .tooManyRedirects: return try await failure(texts.pageUnreachable)
            }
        }
        let html = String(data: page.response.body, encoding: .utf8) ?? String(decoding: page.response.body, as: UTF8.self)
        guard let found = SchemaRecipeParser.recipes(inHTML: html, pageURL: page.finalURL).first else {
            req.logger.warning("URL import failed for \(host): no recipe on the page")
            return try await failure(texts.noRecipeFound)
        }

        let importer = req.importer
        var notices = [texts.checkAndSave]
        if found.notes.contains(.timeUnreadable) { notices.append(texts.noteTimeUnreadable) }
        var form = RecipeForm()
        form.title = found.input.title
        form.description = found.input.description
        form.servings = found.input.servings
        form.prepMinutes = found.input.prepMinutes.map(String.init)
        form.cookMinutes = found.input.cookMinutes.map(String.init)
        form.totalMinutes = found.input.totalMinutes.map(String.init)
        form.sourceURL = found.input.sourceURL
        form.ingredients = RecipeText.text(ingredients: found.input.ingredients)
        form.instructions = RecipeText.text(instructions: found.input.instructions)
        if !found.imageURLs.isEmpty {
            if let data = await importer.fetchImage(found.imageURLs) {
                form.pendingImage = try? req.application.images.saveTemporary(data, texts: texts)
            }
            if form.pendingImage == nil { notices.append(texts.noteImageMissing) }
        }
        let duplicate = try await importer.existing(sourceURL: found.input.sourceURL, title: found.input.title)
        req.logger.info("URL import by \(req.actorName): \(host) → \"\(found.input.title.logSafe)\"\(duplicate != nil ? " (already exists)" : "")")
        let formPage = RecipeFormPage(nav: try await req.nav(.newRecipe), values: form, recipe: nil, errors: [], texts: texts,
                                      tab: .url, notices: notices, duplicate: duplicate)
        return try await HTMLResponse(formPage).encodeResponse(for: req)
    }
}
