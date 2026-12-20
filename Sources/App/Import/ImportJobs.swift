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
    private var jobs: [UUID: ImportJob] = [:]

    /// Registers a new import.
    /// - Returns: Its ID, or nil while the person has an active import.
    func start(userID: UUID, filename: String, now: Date) -> UUID? {
        prune(now: now)
        guard !jobs.values.contains(where: { $0.userID == userID && $0.isActive }) else { return nil }
        let job = ImportJob(id: UUID(), userID: userID, filename: filename, state: .reading, startedAt: now)
        jobs[job.id] = job
        return job.id
    }

    /// Moves an import to a new state; finished and failed imports get their end time.
    func update(_ id: UUID, _ state: ImportJobState, now: Date) {
        guard var job = jobs[id] else { return }
        job.state = state
        if !job.isActive { job.finishedAt = now }
        jobs[id] = job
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
