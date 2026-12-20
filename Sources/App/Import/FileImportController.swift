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
        let userID = try user.requireID()
        let jobs = req.application.importJobs
        guard let id = await jobs.start(userID: userID, filename: file.filename, now: .now) else {
            return try await uploadPage(req, error: texts.importAlreadyRunning, status: .unprocessableEntity)
        }
        let data = Data(file.data.readableBytesView)
        let filename = file.filename
        let app = req.application
        let service = ImportService(db: app.db, texts: texts, images: app.images, fetcher: app.fetcher, logger: app.logger)
        req.logger.info("File import by \(user.displayName) started: \(filename.logSafe) (\(data.count) bytes)")
        Task {
            await Self.runImport(id: id, data: data, filename: filename, userID: userID, service: service, jobs: jobs)
        }
        return req.redirect(to: "/imports/\(id.uuidString)", redirectType: .normal)
    }

    /// Runs one import and records its progress and result.
    static func runImport(id: UUID, data: Data, filename: String, userID: UUID, service: ImportService, jobs: ImportJobs) async {
        let texts = service.texts
        do {
            guard let user = try await User.find(userID, on: service.db) else {
                await jobs.update(id, .failed(texts.importFailed), now: .now)
                return
            }
            let summary = try await service.importFile(data, filename: filename, by: user) { progress in
                await jobs.update(id, .running(progress), now: .now)
            }
            await jobs.update(id, .finished(summary), now: .now)
        } catch let error as ImportError {
            service.logger.warning("File import of \(filename.logSafe) failed: \(error)")
            let message = switch error {
            case .unknownFormat: texts.fileUnknownFormat
            case .tooLarge: texts.fileTooLarge
            case .unreadable: texts.fileUnreadable
            }
            await jobs.update(id, .failed(message), now: .now)
        } catch {
            service.logger.error("File import of \(filename.logSafe) failed: \(String(describing: error))")
            await jobs.update(id, .failed(texts.importFailed), now: .now)
        }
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
