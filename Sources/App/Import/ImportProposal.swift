import Fluent
import Foundation
import Vapor

/// A recipe read from a web page, to be checked and saved by the person (spec „Import über eine Web-Adresse“).
struct ImportProposal: Sendable {
    var input: RecipeInput
    /// A pending image, claimed when the recipe is saved.
    var pendingImage: String?
    /// The recipe this one would duplicate.
    var duplicate: Recipe?
    var notes: [ImportNote]
}

/// Why a web address gave no proposal.
enum ProposalError: Error, Equatable {
    case addressInvalid, addressNotAllowed, pageTooLarge, pageUnreachable, noRecipeFound
    /// The person has a web-address import running, or the server is busy with others.
    case busy
}

extension ImportService {
    /// Loads a page and reads its first schema.org recipe; an address without scheme is tried with `https://`.
    /// Nothing is saved except a pending image (kept an hour).
    /// - Parameters:
    ///   - address: What the person typed.
    ///   - user: Who asks (for the log).
    /// - Throws: `ProposalError`, database errors.
    func proposal(for address: String, by user: User) async throws -> ImportProposal {
        guard let gate = proposalGate else { return try await loadProposal(for: address, by: user) }
        let userID = try user.requireID()
        guard await gate.enter(userID) else {
            logger.warning("URL import by \(user.displayName) refused: another one is still running")
            throw ProposalError.busy
        }
        do {
            let proposal = try await loadProposal(for: address, by: user)
            await gate.leave(userID)
            return proposal
        } catch {
            await gate.leave(userID)
            throw error
        }
    }

    private func loadProposal(for address: String, by user: User) async throws -> ImportProposal {
        let raw = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = raw.contains("://") || raw.isEmpty ? raw : "https://\(raw)"
        guard let url = URL(string: normalized), let host = url.host, !host.isEmpty else {
            logger.warning("URL import by \(user.displayName) failed: \(ProposalError.addressInvalid)")
            throw ProposalError.addressInvalid
        }
        logger.info("URL import by \(user.displayName): loading \(host.logSafe)")
        let page: (finalURL: URL, response: FetchResponse)
        do {
            page = try await fetcher.fetch(url, maxBytes: 5 * 1_024 * 1_024)
        } catch let error as FetchError {
            logger.warning("URL import failed for \(host.logSafe): \(error)")
            switch error {
            case .invalidURL: throw ProposalError.addressInvalid
            case .blockedAddress: throw ProposalError.addressNotAllowed
            case .tooLarge: throw ProposalError.pageTooLarge
            case .httpStatus, .unreachable, .tooManyRedirects: throw ProposalError.pageUnreachable
            }
        }
        let html = String(data: page.response.body, encoding: .utf8) ?? String(decoding: page.response.body, as: UTF8.self)
        guard let found = SchemaRecipeParser.recipes(inHTML: html, pageURL: page.finalURL).first else {
            logger.warning("URL import failed for \(host.logSafe): no recipe on the page")
            throw ProposalError.noRecipeFound
        }
        var proposal = ImportProposal(input: found.input, pendingImage: nil, duplicate: nil,
                                      notes: found.notes.filter { $0 == .timeUnreadable })
        if !found.imageURLs.isEmpty {
            if let data = await fetchImage(found.imageURLs) { proposal.pendingImage = store { try images.saveTemporary(data, texts: texts) } }
            if proposal.pendingImage == nil { proposal.notes.append(.imageMissing) }
        }
        proposal.duplicate = try await existing(sourceURL: found.input.sourceURL, title: found.input.title)
        logger.info("URL import by \(user.displayName): \(host.logSafe) → \"\(found.input.title.logSafe)\"\(proposal.duplicate != nil ? " (already exists)" : "")")
        return proposal
    }

    /// Starts a file import in the background.
    /// - Returns: The job's ID, or nil while the person has an import running.
    func startJob(_ data: Data, filename: String, by user: User, jobs: ImportJobs) async throws -> UUID? {
        let userID = try user.requireID()
        guard let id = await jobs.start(userID: userID, filename: filename, now: .now) else { return nil }
        logger.info("File import by \(user.displayName) started: \(filename.logSafe) (\(data.count) bytes)")
        let service = self
        Task.detached {
            await service.runJob(id: id, data: data, filename: filename, userID: userID, jobs: jobs)
        }
        return id
    }

    /// Runs one import and records its progress and result.
    func runJob(id: UUID, data: Data, filename: String, userID: UUID, jobs: ImportJobs) async {
        do {
            guard let user = try await User.find(userID, on: db) else {
                await jobs.update(id, .failed(texts.importFailed), now: .now)
                return
            }
            let summary = try await importFile(data, filename: filename, by: user) { progress in
                await jobs.update(id, .running(progress), now: .now)
            }
            await jobs.update(id, .finished(summary), now: .now)
        } catch let error as ImportError {
            logger.warning("File import of \(filename.logSafe) failed: \(error)")
            let message = switch error {
            case .unknownFormat: texts.fileUnknownFormat
            case .tooLarge: texts.fileTooLarge
            case .unreadable: texts.fileUnreadable
            }
            await jobs.update(id, .failed(message), now: .now)
        } catch {
            logger.error("File import of \(filename.logSafe) failed: \(String(describing: error))")
            await jobs.update(id, .failed(texts.importFailed), now: .now)
        }
    }
}

extension ProposalError {
    /// The text for people.
    func message(_ texts: Texts) -> String {
        switch self {
        case .addressInvalid: texts.addressInvalid
        case .addressNotAllowed: texts.addressNotAllowed
        case .pageTooLarge: texts.pageTooLarge
        case .pageUnreachable: texts.pageUnreachable
        case .noRecipeFound: texts.noRecipeFound
        case .busy: texts.importURLBusy
        }
    }

    /// The stable API code.
    var code: String {
        switch self {
        case .addressInvalid: "address_invalid"
        case .addressNotAllowed: "address_not_allowed"
        case .pageTooLarge: "page_too_large"
        case .pageUnreachable: "page_unreachable"
        case .noRecipeFound: "no_recipe_found"
        case .busy: "too_many_requests"
        }
    }
}
