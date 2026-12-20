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
        let proposal: ImportProposal
        do {
            proposal = try await req.importer.proposal(for: raw, by: try req.currentUser)
        } catch let error as ProposalError {
            return try await HTMLResponse(status: error == .busy ? .tooManyRequests : .unprocessableEntity,
                                          ImportURLPage(nav: try await req.nav(.newRecipe), url: raw, error: error.message(texts), texts: texts))
                .encodeResponse(for: req)
        }
        var notices = [texts.checkAndSave]
        if proposal.notes.contains(.timeUnreadable) { notices.append(texts.noteTimeUnreadable) }
        if proposal.notes.contains(.imageMissing) { notices.append(texts.noteImageMissing) }
        let input = proposal.input
        var form = RecipeForm()
        form.title = input.title
        form.description = input.description
        form.servings = input.servings
        form.prepMinutes = input.prepMinutes.map(String.init)
        form.cookMinutes = input.cookMinutes.map(String.init)
        form.totalMinutes = input.totalMinutes.map(String.init)
        form.sourceURL = input.sourceURL
        form.ingredients = RecipeText.text(ingredients: input.ingredients)
        form.instructions = RecipeText.text(instructions: input.instructions)
        form.pendingImage = proposal.pendingImage
        let formPage = RecipeFormPage(nav: try await req.nav(.newRecipe), values: form, recipe: nil, errors: [], texts: texts,
                                      tab: .url, notices: notices, duplicate: proposal.duplicate)
        return try await HTMLResponse(formPage).encodeResponse(for: req)
    }
}
