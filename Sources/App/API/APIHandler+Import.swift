import CookSwiftyAPI
import Fluent
import Foundation
import OpenAPIRuntime
import Vapor

extension APIHandler {
    /// `POST /api/v1/import/url`: the proposal; nothing is created.
    func importURL(_ input: Operations.importURL.Input) async throws -> Operations.importURL.Output {
        let user = try APIContext.requireUser()
        let req = try APIContext.request()
        guard case .json(let body) = input.body else { throw APIError.invalidInput(req.texts.badRequest, status: .badRequest) }
        let proposal: ImportProposal
        do {
            proposal = try await req.importer.proposal(for: body.url, by: user)
        } catch let error as ProposalError {
            throw APIError(status: error == .busy ? .tooManyRequests : .unprocessableEntity, code: error.code,
                           message: error.message(req.texts))
        }
        let recipe = proposal.input
        let output = Components.Schemas.ImportProposal(
            recipe: .init(title: recipe.title, description: recipe.description, servings: recipe.servings,
                          prepMinutes: recipe.prepMinutes, cookMinutes: recipe.cookMinutes, totalMinutes: recipe.totalMinutes,
                          source: recipe.sourceURL,
                          ingredients: recipe.ingredients.map { .init(text: $0.text, isHeading: $0.isHeading) },
                          instructions: recipe.instructions.map { .init(text: $0.text, isHeading: $0.isHeading) }),
            pendingImage: proposal.pendingImage,
            duplicate: try proposal.duplicate.map { .init(id: try $0.requireID().uuidString, title: $0.title) },
            notes: proposal.notes.map { Self.noteKind($0).kind })
        return .ok(.init(body: .json(output)))
    }

    /// `POST /api/v1/import/file`: refused before the body is read while an import of the person runs or no upload slot
    /// is free (429); then the body is collected and the import runs in the background.
    func importFile(_ input: Operations.importFile.Input) async throws -> Operations.importFile.Output {
        let user = try APIContext.requireUser()
        let req = try APIContext.request()
        let userID = try user.requireID()
        let jobs = req.application.importJobs
        if await jobs.hasActive(userID: userID) {
            throw APIError(status: .tooManyRequests, code: "too_many_requests", message: req.texts.importAlreadyRunning)
        }
        let gate = req.application.importUploadGate
        guard await gate.enter(userID) else {
            throw APIError(status: .tooManyRequests, code: "too_many_requests", message: req.texts.importServerBusy)
        }
        let data: Data
        do {
            guard case .binary(let body) = input.body else { throw APIError.invalidInput(req.texts.badRequest, status: .badRequest) }
            data = try await Data(collecting: body, upTo: BodyLimitMiddleware.limits["importFile"] ?? 200 * 1_024 * 1_024)
            await gate.leave(userID)
        } catch {
            await gate.leave(userID)
            throw error
        }
        guard data.count > 0 else { throw APIError.invalidInput(req.texts.fileMissing) }
        guard let id = try await req.backgroundImporter.startJob(data, filename: input.query.filename, by: user, jobs: jobs) else {
            throw APIError(status: .tooManyRequests, code: "too_many_requests", message: req.texts.importAlreadyRunning)
        }
        guard let job = await jobs.job(id, userID: userID, now: .now) else { throw APIError.notFound(req.texts) }
        return .accepted(.init(body: .json(Self.importJob(job))))
    }

    /// `GET /api/v1/import/jobs/{id}`: another person's import is unknown (404).
    func getImportJob(_ input: Operations.getImportJob.Input) async throws -> Operations.getImportJob.Output {
        let user = try APIContext.requireUser()
        let req = try APIContext.request()
        guard let id = UUID(uuidString: input.path.id),
              let job = await req.application.importJobs.job(id, userID: try user.requireID(), now: .now) else {
            throw APIError.notFound(req.texts)
        }
        return .ok(.init(body: .json(Self.importJob(job))))
    }

    /// The API form of an import job.
    static func importJob(_ job: ImportJob) -> Components.Schemas.ImportJob {
        var output = Components.Schemas.ImportJob(id: job.id.uuidString, filename: job.filename, status: .reading)
        switch job.state {
        case .reading:
            break
        case .running(let progress):
            output.status = .running
            output.done = progress.done
            output.total = progress.total
        case .finished(let summary):
            output.status = .finished
            output.summary = .init(
                created: summary.created.map { .init(id: $0.id.uuidString, title: $0.title) },
                skipped: summary.skipped,
                failed: summary.failed.map { .init(title: $0.title, reason: $0.reason) },
                notes: summary.notes.map { note in
                    let (kind, detail) = noteKind(note.note)
                    return .init(title: note.title, kind: kind, detail: detail)
                })
        case .failed(let message):
            output.status = .failed
            output.message = message
        }
        return output
    }

    /// The API kind of a note and the name or text it is about.
    static func noteKind(_ note: ImportNote) -> (kind: Components.Schemas.ImportNoteKind, detail: String?) {
        switch note {
        case .timeUnreadable: (.time_unreadable, nil)
        case .imageMissing: (.image_missing, nil)
        case .commentWithoutAccount(let name): (.comment_without_account, name)
        case .sourceDropped(let source): (.source_dropped, source)
        }
    }
}
