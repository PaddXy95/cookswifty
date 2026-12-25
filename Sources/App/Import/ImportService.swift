import Fluent
import Foundation
import Logging
import Vapor

/// What an import did (spec „Zusammenfassung“).
struct ImportSummary: Sendable, Equatable {
    struct Created: Sendable, Equatable {
        let id: UUID
        let title: String
    }

    struct Failed: Sendable, Equatable {
        let title: String
        let reason: String

        init(title: String, reason: String) {
            self.title = ImportSummary.short(title)
            self.reason = ImportSummary.short(reason)
        }
    }

    struct Note: Sendable, Equatable {
        let title: String
        let note: ImportNote

        init(title: String, note: ImportNote) {
            self.title = ImportSummary.short(title)
            self.note = note.shortened
        }
    }

    /// Texts from the file are kept at most this long, so a finished import holds little memory.
    static let maxText = 200

    /// A text cut to `maxText` characters plus „…“.
    static func short(_ text: String) -> String {
        text.count > maxText ? String(text.prefix(maxText)) + "…" : text
    }

    var created: [Created] = []
    /// Titles of duplicates that were left out.
    var skipped: [String] = []
    var failed: [Failed] = []
    var notes: [Note] = []
}

/// Creates recipes from imports: duplicates, images, the importer's own stars, comments by matching user name.
struct ImportService {
    /// At most this many image addresses are tried per recipe.
    static let maxImageAttempts = 3
    let db: any Database
    let texts: Texts
    let images: ImageStore
    let fetcher: SafeFetcher
    let logger: Logger
    /// One web-address import per person and a few in all (nil in tests that do not need it).
    var proposalGate: ImportUploadGate? = nil

    /// Imports every recipe of a file.
    /// - Parameters:
    ///   - data: The uploaded file.
    ///   - filename: Its name (for the log).
    ///   - user: The importer.
    ///   - progress: Told the number of recipes before the first and after each one.
    /// - Returns: What was created, skipped, failed and not taken over.
    /// - Throws: `ImportError` when the file cannot be read; database errors.
    func importFile(_ data: Data, filename: String, by user: User,
                    progress: @Sendable (ImportProgress) async -> Void = { _ in }) async throws -> ImportSummary {
        let batch = try ImportFile.read(data, filename: filename)
        let users = try await User.query(on: db).all()
        var byUsername: [String: User] = [:]
        for candidate in users {
            if let name = candidate.username?.lowercased(), !name.isEmpty, byUsername[name] == nil { byUsername[name] = candidate }
        }
        var summary = ImportSummary()
        for failure in batch.failures {
            let reason = switch failure.reason {
            case .noTitle: texts.importNoTitle
            case .tooLarge: texts.fileTooLarge
            case .unreadable: texts.fileUnreadable
            }
            summary.failed.append(.init(title: failure.name, reason: reason))
        }
        logger.info("Import by \(user.displayName) from \(filename.logSafe): \(batch.recipes.count) recipes found")
        for failure in summary.failed { logger.warning("Import: failed \"\(failure.title.logSafe)\": \(failure.reason.logSafe)") }
        await progress(ImportProgress(done: 0, total: batch.recipes.count))
        for (index, recipe) in batch.recipes.enumerated() {
            try await importOne(recipe, single: batch.recipes.count == 1, by: user, users: byUsername, into: &summary)
            await progress(ImportProgress(done: index + 1, total: batch.recipes.count))
        }
        logger.info("Import by \(user.displayName) from \(filename.logSafe): \(summary.created.count) created, \(summary.skipped.count) skipped, \(summary.failed.count) failed")
        return summary
    }

    /// The recipe an import would duplicate: same source web address, or without one (also for a plain-text source such as
    /// „Recipe Keeper“) the same title (any case).
    /// - Parameters:
    ///   - sourceURL: The source address, if any.
    ///   - title: The title.
    /// - Returns: The existing recipe, or nil.
    func existing(sourceURL: String?, title: String) async throws -> Recipe? {
        if let sourceURL, RecipeService.webAddress(sourceURL) != nil {
            return try await Recipe.query(on: db).filter(\.$sourceURL == sourceURL).first()
        }
        let key = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return try await Recipe.query(on: db).filter(\.$titleKey == key).first()
    }

    /// Loads the first usable image (JPEG, PNG or WebP, at most 10 MB) of a list of addresses.
    /// - Parameter urls: The addresses, best first.
    /// - Returns: The image bytes, or nil when none worked.
    func fetchImage(_ urls: [URL]) async -> Data? {
        for url in urls.prefix(Self.maxImageAttempts) {
            do {
                let (_, response) = try await fetcher.fetch(url, maxBytes: ImageStore.maxBytes)
                if ImageStore.kind(of: response.body) != nil {
                    logger.info("Import image from \((url.host ?? "?").logSafe) loaded (\(response.body.count / 1_024) KB)")
                    return response.body
                }
                logger.warning("Import image from \((url.host ?? "?").logSafe) is not JPEG, PNG or WebP")
            } catch {
                logger.warning("Import image from \((url.host ?? "?").logSafe) failed: \(String(describing: error))")
            }
        }
        return nil
    }

    /// Stores an image; a failure (quota, disk full) is logged, the recipe goes on without its image.
    func store(_ save: () throws -> String) -> String? {
        do { return try save() } catch {
            logger.warning("Import image not stored: \(((error as? any AbortError)?.reason ?? String(describing: error)).logSafe)")
            return nil
        }
    }

    private func importOne(_ imported: ImportedRecipe, single: Bool, by user: User, users: [String: User],
                           into summary: inout ImportSummary) async throws {
        let title = imported.input.title
        var notes = imported.notes
        var input = imported.input
        let valid: RecipeInput
        do {
            valid = try validated(&input, notes: &notes)
        } catch let error as any AbortError {
            summary.failed.append(.init(title: title, reason: error.reason))
            logger.warning("Import: failed \"\(title.logSafe)\": \(error.reason.logSafe)")
            return
        }
        if try await existing(sourceURL: valid.sourceURL, title: valid.title) != nil {
            summary.skipped.append(ImportSummary.short(title))
            logger.info("Import: skipped \"\(title.logSafe)\" (already exists)")
            return
        }
        var imageFile: String?
        if let source = imported.image {
            imageFile = store { try images.save(try source.load(), texts: texts) }
            if imageFile == nil { notes.append(.imageMissing) }
        } else if !imported.imageURLs.isEmpty {
            if single, let data = await fetchImage(imported.imageURLs) { imageFile = store { try images.save(data, texts: texts) } }
            if imageFile == nil { notes.append(.imageMissing) }
        } else if imported.expectsImage {
            notes.append(.imageMissing)
        }

        let recipe: Recipe
        do {
            recipe = try await RecipeService(db: db, texts: texts).create(input, by: user, imageFile: imageFile)
        } catch {
            if let imageFile { images.delete(imageFile) }
            if let abort = error as? any AbortError {
                summary.failed.append(.init(title: title, reason: abort.reason))
                logger.warning("Import: failed \"\(title.logSafe)\": \(abort.reason.logSafe)")
                return
            }
            throw error
        }
        let id = try recipe.requireID()
        if let createdAt = imported.createdAt {
            recipe.createdAt = createdAt
            try await recipe.save(on: db)
        }
        if let stars = imported.stars {
            try await RatingService(db: db, texts: texts).set(recipeID: id, user: user, stars: stars)
        }
        let comments = CommentService(db: db, texts: texts)
        for comment in imported.comments {
            // Only an admin may put comments under other accounts; everyone else only under their own.
            guard let name = comment.username, let author = users[name.lowercased()], user.isAdmin || author.id == user.id else {
                notes.append(.commentWithoutAccount(comment.username ?? "?"))
                continue
            }
            try await comments.add(recipeID: id, user: author, text: String(comment.text.prefix(CommentService.maxLength)),
                                   now: comment.createdAt ?? .now)
        }
        summary.created.append(.init(id: id, title: title))
        summary.notes += notes.map { ImportSummary.Note(title: title, note: $0) }
        let missing = notes.map(\.logText).joined(separator: ", ")
        logger.info("Import: created \"\(title.logSafe)\"\(imageFile != nil ? " with image" : "")\(missing.isEmpty ? "" : " – \(missing)")")
    }
}

extension ImportService {
    /// Validates an imported recipe; a source that is not allowed (e.g. `javascript:`) is left out with a note instead of
    /// failing the recipe.
    /// - Parameters:
    ///   - input: The input; its source is cleared when dropped.
    ///   - notes: Gets `sourceDropped` when the source is left out.
    /// - Returns: The validated input.
    /// - Throws: 422 for anything else that is invalid.
    func validated(_ input: inout RecipeInput, notes: inout [ImportNote]) throws -> RecipeInput {
        do {
            return try RecipeService.validate(input, texts: texts)
        } catch let error as any AbortError where error.reason == texts.sourceInvalid {
            notes.append(.sourceDropped(input.sourceURL ?? ""))
            input.sourceURL = nil
            return try RecipeService.validate(input, texts: texts)
        }
    }
}

extension Request {
    /// Import rules for this request.
    var importer: ImportService {
        ImportService(db: db, texts: texts, images: application.images, fetcher: application.fetcher, logger: logger,
                      proposalGate: application.proposalGate)
    }

    /// Import rules for work that outlives the request (background jobs): application database and logger.
    var backgroundImporter: ImportService {
        ImportService(db: application.db, texts: texts, images: application.images, fetcher: application.fetcher,
                      logger: application.logger)
    }
}
