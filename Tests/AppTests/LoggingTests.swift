@testable import App
import Fluent
import Foundation
import Testing
import Vapor
import VaporTesting

@Suite("Logging")
struct LoggingTests {
    /// An empty or misspelled LOG_LEVEL used to fall back to `notice`, which hides everything but „Server started“.
    @Test func unusableLogLevelsBecomeInfo() {
        for value in [nil, "", "  ", "information"] { #expect(LogLevel.effective(value) == "info", "\(value ?? "nil")") }
        #expect(LogLevel.effective("DEBUG") == "debug")
        #expect(LogLevel.effective(" warning ") == "warning")
    }

    func service(_ app: Application, _ log: LogCapture, getter: FakeGetter = FakeGetter()) -> ImportService {
        ImportService(db: app.db, texts: .de, images: app.images, fetcher: SafeFetcher(resolver: FakeResolver(), getter: getter),
                      logger: log.logger)
    }

    @Test func fileImportLogsEveryRecipe() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, name: "Patrick")
            _ = try await RecipeService(db: app.db, texts: .de).create(RecipeInput(title: "Brot"), by: user, imageFile: nil)
            let log = LogCapture()
            let json = #"[{"@type":"Recipe","name":"Tee","totalTime":"ewig"},{"@type":"Recipe","name":"Brot"},{"@type":"Recipe","name":""}]"#
            _ = try await service(app, log).importFile(Data(json.utf8), filename: "r.json", by: user)
            #expect(log.contains("info", "r.json", "2 recipes"))
            #expect(log.contains("info", "created", "\"Tee\""))
            #expect(log.contains("info", "\"Tee\"", "time unreadable"))
            #expect(log.contains("info", "skipped", "\"Brot\"", "already exists"))
            #expect(log.contains("warning", "failed", "r.json", Texts.de.importNoTitle))
            #expect(log.contains("info", "1 created, 1 skipped, 1 failed"))
        }
    }

    @Test func importedTitlesCannotForgeLogLines() async throws {
        try await withTestApp { app in
            let user = try await createUser(app)
            let log = LogCapture()
            let json = #"{"@type":"Recipe","name":"Tee\u001b[31m"}"#
            _ = try await service(app, log).importFile(Data(json.utf8), filename: "r.json", by: user)
            #expect(!log.lines.contains { $0.contains("\u{1b}") })
        }
    }

    @Test func urlImportLogsStartAndImage() async throws {
        try await withTestApp { app in
            let user = try await createUser(app, name: "Patrick")
            let getter = FakeGetter()
            getter.set("https://test.example/apfelkuchen", html: String(decoding: try fixture("schema-sections", "html"), as: UTF8.self))
            getter.set("https://test.example/a-large.jpg", headers: ["content-type": "image/jpeg"], body: ImageBytes.jpeg)
            let log = LogCapture()
            _ = try await service(app, log, getter: getter).proposal(for: "https://test.example/apfelkuchen", by: user)
            #expect(log.contains("info", "URL import by Patrick", "loading", "test.example"))
            #expect(log.contains("info", "Import image", "test.example", "loaded"))
            await #expect(throws: ProposalError.self) { try await service(app, log).proposal(for: "https://", by: user) }
            #expect(log.contains("warning", "URL import", "addressInvalid"))
        }
    }

    @Test func dailyCleanupAlwaysLogs() async throws {
        try await withTestApp { app in
            let log = LogCapture()
            await runDailyCleanup(db: app.db, logger: log.logger)
            #expect(log.contains("info", "Daily cleanup", "0 idle sessions", "0 expired device tokens"))
        }
    }

    @Test func pendingImageCleanupLogsRemovals() async throws {
        try await withTestApp { app in
            let log = LogCapture()
            runPendingImageCleanup(images: app.images, now: .now, logger: log.logger)
            #expect(log.lines.isEmpty)
            _ = try app.images.saveTemporary(ImageBytes.png, texts: .de)
            runPendingImageCleanup(images: app.images, now: .now.addingTimeInterval(7_200), logger: log.logger)
            #expect(log.contains("info", "1 unused import image"))
        }
    }
}
