import Fluent
import Foundation
import Vapor

/// How far an import is.
struct ImportProgress: Sendable, Equatable {
    var done: Int
    var total: Int
}

/// The stages of a background file import.
enum ImportJobState: Sendable, Equatable {
    case reading
    case running(ImportProgress)
    case finished(ImportSummary)
    /// The message to show.
    case failed(String)
}

/// One background file import (spec „Nachträge“: the page may be closed, progress is shown).
struct ImportJob: Sendable, Equatable {
    let id: UUID
    let userID: UUID
    let filename: String
    var state: ImportJobState
    let startedAt: Date
    var finishedAt: Date? = nil

    var isActive: Bool {
        switch state {
        case .reading, .running: true
        case .finished, .failed: false
        }
    }
}

/// The background imports, in memory only: a restart forgets them (recipes created so far stay, a new import skips
/// them). Finished imports are kept for a day; each person runs at most one import at a time.
actor ImportJobs {
    static let keepFinished: TimeInterval = 86_400
    /// Finished imports kept per person.
    static let keepFinishedPerUser = 3
    private var jobs: [UUID: ImportJob] = [:]

    /// Registers a new import.
    /// - Returns: Its ID, or nil while the person has an active import.
    func start(userID: UUID, filename: String, now: Date) -> UUID? {
        prune(now: now)
        guard !jobs.values.contains(where: { $0.userID == userID && $0.isActive }) else { return nil }
        let job = ImportJob(id: UUID(), userID: userID, filename: ImportSummary.short(filename), state: .reading, startedAt: now)
        jobs[job.id] = job
        return job.id
    }

    /// Moves an import to a new state; finished and failed imports get their end time.
    func update(_ id: UUID, _ state: ImportJobState, now: Date) {
        guard var job = jobs[id] else { return }
        job.state = state
        if !job.isActive { job.finishedAt = now }
        jobs[id] = job
        if !job.isActive { dropOldFinished(userID: job.userID) }
    }

    /// Whether the person has an import that is still running.
    func hasActive(userID: UUID) -> Bool {
        jobs.values.contains { $0.userID == userID && $0.isActive }
    }

    private func dropOldFinished(userID: UUID) {
        let finished = jobs.values.filter { $0.userID == userID && !$0.isActive }
            .sorted { ($0.finishedAt ?? $0.startedAt) > ($1.finishedAt ?? $1.startedAt) }
        for job in finished.dropFirst(Self.keepFinishedPerUser) { jobs[job.id] = nil }
    }

    /// An import of this person; nil for another person's or an expired one.
    func job(_ id: UUID, userID: UUID, now: Date) -> ImportJob? {
        prune(now: now)
        guard let job = jobs[id], job.userID == userID else { return nil }
        return job
    }

    /// The person's most recent import.
    func latest(userID: UUID, now: Date) -> ImportJob? {
        prune(now: now)
        return jobs.values.filter { $0.userID == userID }.max { $0.startedAt < $1.startedAt }
    }

    private func prune(now: Date) {
        jobs = jobs.filter { _, job in
            guard let finishedAt = job.finishedAt else { return true }
            return now.timeIntervalSince(finishedAt) < Self.keepFinished
        }
    }
}

extension Application {
    private struct ImportJobsKey: StorageKey { typealias Value = ImportJobs }

    /// The background imports.
    var importJobs: ImportJobs {
        if let jobs = storage[ImportJobsKey.self] { return jobs }
        let jobs = ImportJobs()
        storage[ImportJobsKey.self] = jobs
        return jobs
    }
}

/// Admits file uploads before their body is read: one per person and a few in all, so parallel 200 MB uploads cannot
/// fill the memory.
actor ImportUploadGate {
    let limit: Int
    private var uploading: Set<UUID> = []

    init(limit: Int = 2) { self.limit = limit }

    /// Takes a slot; false when the person already uploads or all slots are taken.
    func enter(_ userID: UUID) -> Bool {
        guard !uploading.contains(userID), uploading.count < limit else { return false }
        uploading.insert(userID)
        return true
    }

    func leave(_ userID: UUID) {
        uploading.remove(userID)
    }
}

/// Refuses a file upload before its body is collected while the person has an import running or no upload slot is
/// free (429).
struct ImportUploadLimit: AsyncMiddleware {
    func respond(to request: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        let userID = try request.currentUser.requireID()
        if await request.application.importJobs.hasActive(userID: userID) {
            throw Abort(.tooManyRequests, reason: request.texts.importAlreadyRunning)
        }
        let gate = request.application.importUploadGate
        guard await gate.enter(userID) else { throw Abort(.tooManyRequests, reason: request.texts.importServerBusy) }
        do {
            let response = try await next.respond(to: request)
            await gate.leave(userID)
            return response
        } catch {
            await gate.leave(userID)
            throw error
        }
    }
}

extension Application {
    private struct ProposalGateKey: StorageKey { typealias Value = ImportUploadGate }

    /// The slots of the web-address import (one per person, four in all).
    var proposalGate: ImportUploadGate {
        if let gate = storage[ProposalGateKey.self] { return gate }
        let gate = ImportUploadGate(limit: 4)
        storage[ProposalGateKey.self] = gate
        return gate
    }

    private struct ImportUploadGateKey: StorageKey { typealias Value = ImportUploadGate }

    /// The upload slots of the file import.
    var importUploadGate: ImportUploadGate {
        if let gate = storage[ImportUploadGateKey.self] { return gate }
        let gate = ImportUploadGate()
        storage[ImportUploadGateKey.self] = gate
        return gate
    }
}
