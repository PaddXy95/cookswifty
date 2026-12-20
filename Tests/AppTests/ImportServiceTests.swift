@testable import App
import Fluent
import Vapor
import Foundation
import Testing

@Suite("ImportService")
struct ImportServiceTests {
    func service(_ app: Application, getter: FakeGetter = FakeGetter()) -> ImportService {
        ImportService(db: app.db, texts: .de, images: app.images, fetcher: SafeFetcher(resolver: FakeResolver(), getter: getter),
                      logger: app.logger)
    }

    func mealie(_ name: String, slug: String, edit: (inout [String: Any]) -> Void = { _ in }) throws -> Data {
        var object = try #require(try JSONSerialization.jsonObject(with: try fixture("mealie-camel", "json")) as? [String: Any])
        object["name"] = name
        object["slug"] = slug
        object["orgURL"] = "https://test.example/\(slug)"
        edit(&object)
        return try JSONSerialization.data(withJSONObject: object)
    }

    func bulk() throws -> Data {
        try makeZip([
            ("recipes/a/a.json", try mealie("Alpha", slug: "a")), ("recipes/a/images/original.webp", ImageBytes.webp),
            ("recipes/b/b.json", try mealie("Beta", slug: "b")),
        ])
    }

    @Test func importsMealieBulkWithImagesStarsAndComments() async throws {
        try await withTestApp { app in
            let importer = try await createUser(app, subject: "p", name: "Patrick", isAdmin: true)
            let anna = try await createUser(app, subject: "a", name: "Anna")
            let summary = try await service(app).importFile(try bulk(), filename: "export.zip", by: importer)
            #expect(summary.created.map(\.title).sorted() == ["Alpha", "Beta"])
            #expect(summary.skipped.isEmpty)
            #expect(summary.failed.isEmpty)
            let alpha = try #require(try await Recipe.query(on: app.db).filter(\.$title == "Alpha").first())
            #expect(alpha.imageFile?.hasSuffix(".webp") == true)
            #expect(alpha.createdAt == MealieRecipeParser.date("2025-03-01T18:30:00"))
            let comments = try await CommentService(db: app.db, texts: .de).list(recipeID: try alpha.requireID())
            #expect(comments.map(\.text) == ["Super lecker!"])
            #expect(comments.first?.userID == anna.id)
            #expect(comments.first?.createdAt == MealieRecipeParser.date("2025-04-02T19:00:00"))
            #expect(summary.notes.contains(ImportSummary.Note(title: "Alpha", note: .commentWithoutAccount("unbekannt"))))
            #expect(summary.notes.contains(ImportSummary.Note(title: "Beta", note: .imageMissing)))
        }
    }

    @Test func onlyAdminsAttributeCommentsToOthers() async throws {
        try await withTestApp { app in
            let importer = try await createUser(app, subject: "p", name: "Patrick")
            _ = try await createUser(app, subject: "a", name: "Anna")
            let data = try mealie("Alpha", slug: "a") { object in
                object["comments"] = [
                    ["text": "Von Anna?", "createdAt": "2025-04-02T19:00:00", "user": ["username": "Anna"]],
                    ["text": "Von mir", "createdAt": "2025-04-03T19:00:00", "user": ["username": "patrick"]],
                ]
            }
            let summary = try await service(app).importFile(data, filename: "a.json", by: importer)
            let recipe = try #require(try await Recipe.query(on: app.db).first())
            let comments = try await CommentService(db: app.db, texts: .de).list(recipeID: try recipe.requireID())
            #expect(comments.map(\.text) == ["Von mir"])
            #expect(comments.first?.userID == importer.id)
            #expect(summary.notes.contains(ImportSummary.Note(title: "Alpha", note: .commentWithoutAccount("Anna"))))
        }
    }

    @Test func summaryTextsAreShortened() async throws {
        try await withTestApp { app in
            let importer = try await createUser(app)
            let data = try mealie(String(repeating: "T", count: 5_000), slug: "a") { object in
                object["comments"] = [["text": "x", "user": ["username": String(repeating: "u", count: 5_000)]]]
            }
            let summary = try await service(app).importFile(data, filename: "a.json", by: importer)
            #expect(summary.failed.allSatisfy { $0.title.count <= ImportSummary.maxText + 1 && $0.reason.count <= ImportSummary.maxText + 1 })
            let short = try mealie("Alpha", slug: "b") { object in
                object["comments"] = [["text": "x", "user": ["username": String(repeating: "u", count: 5_000)]]]
            }
            let notes = try await service(app).importFile(short, filename: "b.json", by: importer).notes
            #expect(notes.allSatisfy { if case .commentWithoutAccount(let name) = $0.note { name.count <= ImportSummary.maxText + 1 } else { true } })
        }
    }

    @Test func starsAreTheImportersOwn() async throws {
        try await withTestApp { app in
            let importer = try await createUser(app, subject: "p", name: "Patrick")
            let other = try await createUser(app, subject: "a", name: "Anna")
            _ = try await service(app).importFile(try mealie("Alpha", slug: "a"), filename: "a.json", by: importer)
            let recipe = try #require(try await Recipe.query(on: app.db).first())
            let ratings = RatingService(db: app.db, texts: .de)
            let mine = try await ratings.stars(recipeID: try recipe.requireID(), userID: try importer.requireID())
            let theirs = try await ratings.stars(recipeID: try recipe.requireID(), userID: try other.requireID())
            #expect(mine == 4)
            #expect(theirs == nil)
        }
    }

    @Test func secondImportSkipsEverything() async throws {
        try await withTestApp { app in
            let importer = try await createUser(app)
            _ = try await service(app).importFile(try bulk(), filename: "export.zip", by: importer)
            let again = try await service(app).importFile(try bulk(), filename: "export.zip", by: importer)
            #expect(again.created.isEmpty)
            #expect(again.skipped.sorted() == ["Alpha", "Beta"])
            #expect(try await Recipe.query(on: app.db).count() == 2)
            #expect(try await RecipeComment.query(on: app.db).count() == 2)
        }
    }

    @Test func duplicateByTitleWithoutSource() async throws {
        try await withTestApp { app in
            let importer = try await createUser(app)
            _ = try await RecipeService(db: app.db, texts: .de).create(RecipeInput(title: "alpha"), by: importer, imageFile: nil)
            let data = try mealie("Alpha", slug: "a") { $0["orgURL"] = nil }
            let summary = try await service(app).importFile(data, filename: "a.json", by: importer)
            #expect(summary.skipped == ["Alpha"])
            let other = try await service(app).existing(sourceURL: "https://elsewhere.example/x", title: "ALPHA")
            #expect(other == nil)
            let byTitle = try await service(app).existing(sourceURL: nil, title: "ALPHA")
            #expect(byTitle?.title == "alpha")
        }
    }

    @Test func invalidRecipeFailsOthersContinue() async throws {
        try await withTestApp { app in
            let importer = try await createUser(app)
            let zip = try makeZip([("recipes/a/a.json", try mealie(String(repeating: "x", count: 300), slug: "a")),
                                   ("recipes/b/b.json", try mealie("Beta", slug: "b"))])
            let summary = try await service(app).importFile(zip, filename: "x.zip", by: importer)
            #expect(summary.created.map(\.title) == ["Beta"])
            #expect(summary.failed.count == 1)
            #expect(summary.failed.first?.reason.isEmpty == false)
        }
    }

    @Test func freeTextSourceIsKept() async throws {
        try await withTestApp { app in
            let importer = try await createUser(app)
            let data = try mealie("Alpha", slug: "a") { $0["orgURL"] = "Omas Kochbuch S. 42" }
            let summary = try await service(app).importFile(data, filename: "a.json", by: importer)
            #expect(summary.created.map(\.title) == ["Alpha"])
            #expect(!summary.notes.contains { if case .sourceDropped = $0.note { true } else { false } })
            #expect(try await Recipe.query(on: app.db).first()?.sourceURL == "Omas Kochbuch S. 42")
        }
    }

    @Test func freeTextSourceDoesNotMakeDuplicates() async throws {
        try await withTestApp { app in
            let importer = try await createUser(app)
            let zip = try makeZip([("recipes/a/a.json", try mealie("Alpha", slug: "a") { $0["orgURL"] = "Recipe Keeper" }),
                                   ("recipes/b/b.json", try mealie("Beta", slug: "b") { $0["orgURL"] = "Recipe Keeper" })])
            let summary = try await service(app).importFile(zip, filename: "x.zip", by: importer)
            #expect(summary.created.map(\.title).sorted() == ["Alpha", "Beta"])
            #expect(summary.skipped.isEmpty)
        }
    }

    @Test func scriptSourceIsDroppedWithNote() async throws {
        try await withTestApp { app in
            let importer = try await createUser(app)
            let data = try mealie("Alpha", slug: "a") { $0["orgURL"] = "javascript:alert(1)" }
            let summary = try await service(app).importFile(data, filename: "a.json", by: importer)
            #expect(summary.created.map(\.title) == ["Alpha"])
            #expect(summary.notes.contains(ImportSummary.Note(title: "Alpha", note: .sourceDropped("javascript:alert(1)"))))
            #expect(try await Recipe.query(on: app.db).first()?.sourceURL == nil)
        }
    }

    @Test func sourceWithSpacesFindsDuplicate() async throws {
        try await withTestApp { app in
            let importer = try await createUser(app)
            let data = try mealie("Alpha", slug: "a") { $0["orgURL"] = "  https://test.example/a  " }
            _ = try await service(app).importFile(data, filename: "a.json", by: importer)
            let again = try await service(app).importFile(data, filename: "a.json", by: importer)
            #expect(again.skipped == ["Alpha"])
        }
    }

    @Test func entryFailuresAppearInSummary() async throws {
        try await withTestApp { app in
            let importer = try await createUser(app)
            let zip = try makeZip([("recipes/x/x.json", try mealie("", slug: "x")), ("recipes/b/b.json", try mealie("Beta", slug: "b"))])
            let summary = try await service(app).importFile(zip, filename: "x.zip", by: importer)
            #expect(summary.created.map(\.title) == ["Beta"])
            #expect(summary.failed == [ImportSummary.Failed(title: "x", reason: Texts.de.importNoTitle)])
        }
    }

    @Test func singleSchemaJSONDownloadsImage() async throws {
        try await withTestApp { app in
            let importer = try await createUser(app)
            let getter = FakeGetter()
            getter.set("https://test.example/p.jpg", headers: ["content-type": "image/jpeg"], body: ImageBytes.jpeg)
            let json = #"{"@type":"Recipe","name":"Pfannkuchen","image":"https://test.example/p.jpg","recipeInstructions":"Backen."}"#
            let summary = try await service(app, getter: getter).importFile(Data(json.utf8), filename: "p.json", by: importer)
            #expect(summary.created.count == 1)
            let recipe = try #require(try await Recipe.query(on: app.db).first())
            #expect(recipe.imageFile?.hasSuffix(".jpg") == true)
            #expect(summary.notes.isEmpty)
        }
    }

    @Test func imageDownloadFailureIsNoted() async throws {
        try await withTestApp { app in
            let importer = try await createUser(app)
            let getter = FakeGetter()
            getter.set("https://test.example/p.jpg", body: ImageBytes.html)
            let json = #"{"@type":"Recipe","name":"Pfannkuchen","image":"https://test.example/p.jpg","totalTime":"ewig"}"#
            let summary = try await service(app, getter: getter).importFile(Data(json.utf8), filename: "p.json", by: importer)
            #expect(summary.created.count == 1)
            #expect(summary.notes == [ImportSummary.Note(title: "Pfannkuchen", note: .timeUnreadable),
                                      ImportSummary.Note(title: "Pfannkuchen", note: .imageMissing)])
        }
    }
}
