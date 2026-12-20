import Foundation
import Vapor

extension RecipesController {
    struct ImportFileForm: Content {
        var file: File?
    }

    /// The upload page of the file import.
    func importFilePage(req: Request) async throws -> Response {
        try await HTMLResponse(ImportPage(nav: try await req.nav(.newRecipe), summary: nil, error: nil, texts: req.texts))
            .encodeResponse(for: req)
    }

    /// `POST /recipes/import-file`: imports every recipe of the file and shows the summary; a file that cannot be read
    /// comes back on the upload page (422).
    func importFile(req: Request) async throws -> Response {
        let texts = req.texts
        func failure(_ message: String) async throws -> Response {
            try await HTMLResponse(status: .unprocessableEntity,
                                   ImportPage(nav: try await req.nav(.newRecipe), summary: nil, error: message, texts: texts))
                .encodeResponse(for: req)
        }
        guard let file = (try? req.content.decode(ImportFileForm.self))?.file, file.data.readableBytes > 0 else {
            return try await failure(texts.fileMissing)
        }
        let summary: ImportSummary
        do {
            summary = try await req.importer.importFile(Data(file.data.readableBytesView), filename: file.filename, by: try req.currentUser)
        } catch let error as ImportError {
            req.logger.warning("File import by \(req.actorName) of \(file.filename) failed: \(error)")
            switch error {
            case .unknownFormat: return try await failure(texts.fileUnknownFormat)
            case .tooLarge: return try await failure(texts.fileTooLarge)
            case .unreadable: return try await failure(texts.fileUnreadable)
            }
        }
        return try await HTMLResponse(ImportPage(nav: try await req.nav(.newRecipe), summary: summary, error: nil, texts: texts))
            .encodeResponse(for: req)
    }
}
