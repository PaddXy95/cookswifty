@testable import App
import Foundation
import Testing
import ZIPFoundation

/// Builds a ZIP in memory.
func makeZip(_ files: [(String, Data)]) throws -> Data {
    let archive = try Archive(data: Data(), accessMode: .create)
    for (path, data) in files {
        try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count), provider: { position, size in
            data.subdata(in: Int(position)..<Int(position) + size)
        })
    }
    return try #require(archive.data)
}

@Suite("ImportFile")
struct ImportArchiveTests {
    func mealie(_ name: String, slug: String) throws -> Data {
        var object = try #require(try JSONSerialization.jsonObject(with: try fixture("mealie-camel", "json")) as? [String: Any])
        object["name"] = name
        object["slug"] = slug
        return try JSONSerialization.data(withJSONObject: object)
    }

    @Test func singleRecipeZip() throws {
        let zip = try makeZip([("kasespatzle.json", try mealie("Käsespätzle", slug: "kasespatzle")), ("original.webp", ImageBytes.webp)])
        let recipes = try ImportFile.read(zip, filename: "kasespatzle.zip")
        #expect(recipes.count == 1)
        #expect(recipes[0].imageData == ImageBytes.webp)
    }

    @Test func bulkExportZip() throws {
        let zip = try makeZip([
            ("recipes/a/a.json", try mealie("A", slug: "a")), ("recipes/a/images/original.webp", ImageBytes.webp),
            ("recipes/a/images/min-original.webp", ImageBytes.webp),
            ("recipes/b/b.json", try mealie("B", slug: "b")),
            ("recipes/c/c.json", try mealie("C", slug: "c")), ("recipes/c/images/original.webp", ImageBytes.webp),
            ("recipes/c/assets/manual.pdf", Data("pdf".utf8)),
        ])
        let recipes = try ImportFile.read(zip, filename: "export.zip").sorted { $0.input.title < $1.input.title }
        #expect(recipes.map(\.input.title) == ["A", "B", "C"])
        #expect(recipes.map { $0.imageData != nil } == [true, false, true])
    }

    @Test func pathTricksIgnored() throws {
        let zip = try makeZip([("../../evil.json", try mealie("Evil", slug: "evil")), ("/abs/x.json", try mealie("Abs", slug: "x")),
                               ("recipes/ok/ok.json", try mealie("Ok", slug: "ok"))])
        let recipes = try ImportFile.read(zip, filename: "x.zip")
        #expect(recipes.map(\.input.title) == ["Ok"])
    }

    @Test func sizeLimit() throws {
        let zip = try makeZip([("recipes/a/a.json", try mealie("A", slug: "a"))])
        #expect(throws: ImportError.tooLarge) { try ImportFile.read(zip, filename: "x.zip", maxTotalBytes: 100) }
    }

    @Test func plainJSONFiles() throws {
        #expect(try ImportFile.read(try fixture("mealie-snake", "json"), filename: "r.json").map(\.input.title) == ["Käsespätzle"])
        #expect(try ImportFile.read(try fixture("schema-array", "json"), filename: "r.json").count == 2)
    }

    @Test func unknownFormat() {
        #expect(throws: ImportError.unknownFormat) { try ImportFile.read(Data("hello".utf8), filename: "notes.txt") }
        #expect(throws: ImportError.unknownFormat) { try ImportFile.read(Data("{\"a\":1}".utf8), filename: "a.json") }
    }
}
