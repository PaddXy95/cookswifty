import Fluent
import Foundation
import Vapor

extension RecipesController {
    struct ImportFileForm: Content {
        var file: File?
    }

    /// The upload page of the file import, with a link to the person's running or last import.
    func importFilePage(req: Request) async throws -> Response {
        try await uploadPage(req, error: nil, status: .ok)
    }

    private func uploadPage(_ req: Request, error: String?, status: HTTPStatus) async throws -> Response {
        let latest = await req.application.importJobs.latest(userID: try req.currentUser.requireID(), now: .now)
        let page = ImportPage(nav: try await req.nav(.newRecipe), error: error, latest: latest, texts: req.texts)
        return try await HTMLResponse(status: status, page).encodeResponse(for: req)
    }

    /// `POST /recipes/import-file`: starts the import in the background and sends the browser to its progress page;
    /// the page may be closed, the import keeps running.
    func importFile(req: Request) async throws -> Response {
        let texts = req.texts
        guard let file = (try? req.content.decode(ImportFileForm.self))?.file, file.data.readableBytes > 0 else {
            return try await uploadPage(req, error: texts.fileMissing, status: .unprocessableEntity)
        }
        let user = try req.currentUser
        guard let id = try await req.backgroundImporter.startJob(Data(file.data.readableBytesView), filename: file.filename, by: user,
                                                       jobs: req.application.importJobs) else {
            return try await uploadPage(req, error: texts.importAlreadyRunning, status: .unprocessableEntity)
        }
        return req.redirect(to: "/imports/\(id.uuidString)", redirectType: .normal)
    }

    private func job(_ req: Request) async throws -> ImportJob {
        guard let id = req.parameters.get("id", as: UUID.self),
              let job = await req.application.importJobs.job(id, userID: try req.currentUser.requireID(), now: .now) else {
            throw Abort(.notFound)
        }
        return job
    }

    /// `GET /imports/:id`: the progress page, later the summary.
    func importJobPage(req: Request) async throws -> Response {
        let page = ImportJobPage(nav: try await req.nav(.newRecipe), job: try await job(req), texts: req.texts)
        return try await HTMLResponse(page).encodeResponse(for: req)
    }

    /// `GET /imports/:id/status`: the status fragment the progress page polls.
    func importJobStatus(req: Request) async throws -> Response {
        try await HTMLResponse(ImportJobStatus(job: try await job(req), texts: req.texts)).encodeResponse(for: req)
    }
}
