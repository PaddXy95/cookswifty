@testable import App
import Foundation
import Testing
import ZIPFoundation

/// Builds a ZIP in memory.
func makeZip(_ files: [(String, Data)], deflate: Bool = false) throws -> Data {
    let archive = try Archive(data: Data(), accessMode: .create)
    for (path, data) in files {
        try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count), compressionMethod: deflate ? .deflate : .none,
                             provider: { position, size in data.subdata(in: Int(position)..<Int(position) + size) })
    }
    return try #require(archive.data)
}

/// Overwrites a 32-bit field of an entry in both its local header and its central directory record.
/// - Parameters:
///   - zip: The archive.
///   - path: The entry.
///   - local: The field's offset in the local header (uncompressed size 22, CRC 14), nil to leave it.
///   - central: The field's offset in the central record (uncompressed size 24, CRC 16).
///   - value: The new value.
func patchZip(_ zip: Data, path: String, local: Int?, central: Int, value: UInt32) -> Data {
    var bytes = [UInt8](zip)
    let name = Array(path.utf8)
    func u16(_ i: Int) -> Int { Int(bytes[i]) | Int(bytes[i + 1]) << 8 }
    func put(_ i: Int) { for k in 0..<4 { bytes[i + k] = UInt8((value >> (8 * UInt32(k))) & 0xff) } }
    var i = 0
    while i + 46 < bytes.count {
        if bytes[i..<i + 4] == [0x50, 0x4b, 0x03, 0x04], let local, Array(bytes[i + 30..<i + 30 + u16(i + 26)]) == name { put(i + local) }
        if bytes[i..<i + 4] == [0x50, 0x4b, 0x01, 0x02], Array(bytes[i + 46..<i + 46 + u16(i + 28)]) == name { put(i + central) }
        i += 1
    }
    return Data(bytes)
}

/// Flips the first data byte of a stored entry, so its checksum no longer matches.
func corruptZip(_ zip: Data, path: String) -> Data {
    var bytes = [UInt8](zip)
    let name = Array(path.utf8)
    func u16(_ i: Int) -> Int { Int(bytes[i]) | Int(bytes[i + 1]) << 8 }
    var i = 0
    while i + 30 < bytes.count {
        if bytes[i..<i + 4] == [0x50, 0x4b, 0x03, 0x04], Array(bytes[i + 30..<i + 30 + u16(i + 26)]) == name {
            bytes[i + 30 + u16(i + 26) + u16(i + 28)] ^= 0xff
            break
        }
        i += 1
    }
    return Data(bytes)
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
        let recipes = try ImportFile.read(zip, filename: "kasespatzle.zip").recipes
        #expect(recipes.count == 1)
        #expect(try recipes[0].image?.load() == ImageBytes.webp)
    }

    @Test func bulkExportZip() throws {
        let zip = try makeZip([
            ("recipes/a/a.json", try mealie("A", slug: "a")), ("recipes/a/images/original.webp", ImageBytes.webp),
            ("recipes/a/images/min-original.webp", ImageBytes.webp),
            ("recipes/b/b.json", try mealie("B", slug: "b")),
            ("recipes/c/c.json", try mealie("C", slug: "c")), ("recipes/c/images/original.webp", ImageBytes.webp),
            ("recipes/c/assets/manual.pdf", Data("pdf".utf8)),
        ])
        let recipes = try ImportFile.read(zip, filename: "export.zip").recipes.sorted { $0.input.title < $1.input.title }
        #expect(recipes.map(\.input.title) == ["A", "B", "C"])
        #expect(recipes.map { $0.image != nil } == [true, false, true])
    }

    @Test func pathTricksIgnored() throws {
        let zip = try makeZip([("../../evil.json", try mealie("Evil", slug: "evil")), ("/abs/x.json", try mealie("Abs", slug: "x")),
                               ("recipes/ok/ok.json", try mealie("Ok", slug: "ok"))])
        let recipes = try ImportFile.read(zip, filename: "x.zip").recipes
        #expect(recipes.map(\.input.title) == ["Ok"])
    }

    @Test func sizeLimit() throws {
        let zip = try makeZip([("recipes/a/a.json", try mealie("A", slug: "a"))])
        #expect(throws: ImportError.tooLarge) { try ImportFile.read(zip, filename: "x.zip", maxTotalBytes: 100) }
    }

    @Test func tooManyEntriesAreRefused() throws {
        let zip = try makeZip((0..<4).map { ("recipes/r\($0)/r\($0).json", try mealie("R\($0)", slug: "r\($0)")) })
        #expect(throws: ImportError.tooLarge) { try ImportFile.read(zip, filename: "x.zip", maxEntries: 3) }
        #expect(try ImportFile.read(zip, filename: "x.zip", maxEntries: 4).recipes.count == 4)
    }

    @Test func lyingSizeHeaderIsCapped() throws {
        let bomb = Data(repeating: 0x20, count: 6 * 1_024 * 1_024) + Data("{}".utf8)
        var zip = try makeZip([("recipes/a/a.json", bomb), ("recipes/b/b.json", try mealie("B", slug: "b"))], deflate: true)
        zip = patchZip(zip, path: "recipes/a/a.json", local: 22, central: 24, value: 100)
        let batch = try ImportFile.read(zip, filename: "x.zip")
        #expect(batch.recipes.map(\.input.title) == ["B"])
        #expect(batch.failures == [ImportFailure(name: "a", reason: .tooLarge)])
    }

    @Test func oversizedImageIsNotLoaded() throws {
        let big = ImageBytes.webp + Data(count: ImageStore.maxBytes)
        var zip = try makeZip([("recipes/a/a.json", try mealie("A", slug: "a")), ("recipes/a/images/original.webp", big)], deflate: true)
        zip = patchZip(zip, path: "recipes/a/images/original.webp", local: 22, central: 24, value: 100)
        let recipe = try #require(try ImportFile.read(zip, filename: "x.zip").recipes.first)
        #expect(throws: ImportError.tooLarge) { _ = try recipe.image?.load() }
    }

    @Test func corruptEntryFailsOnlyItsRecipe() throws {
        var zip = try makeZip([("recipes/a/a.json", try mealie("A", slug: "a")), ("recipes/a/images/original.webp", ImageBytes.webp),
                               ("recipes/b/b.json", try mealie("B", slug: "b")), ("recipes/c/c.json", try mealie("C", slug: "c"))])
        zip = corruptZip(zip, path: "recipes/a/images/original.webp")
        zip = corruptZip(zip, path: "recipes/b/b.json")
        let batch = try ImportFile.read(zip, filename: "x.zip")
        #expect(batch.recipes.map(\.input.title) == ["A", "C"])
        #expect(batch.failures == [ImportFailure(name: "b", reason: .unreadable)])
        #expect(throws: ImportError.unreadable) { _ = try batch.recipes[0].image?.load() }
    }

    @Test func recipeWithoutTitleIsAFailure() throws {
        var object = try #require(try JSONSerialization.jsonObject(with: try fixture("mealie-camel", "json")) as? [String: Any])
        object["name"] = ""
        let zip = try makeZip([("recipes/x/x.json", try JSONSerialization.data(withJSONObject: object)),
                               ("recipes/b/b.json", try mealie("B", slug: "b"))])
        let batch = try ImportFile.read(zip, filename: "x.zip")
        #expect(batch.recipes.map(\.input.title) == ["B"])
        #expect(batch.failures == [ImportFailure(name: "kasespatzle", reason: .noTitle)])
        let single = try ImportFile.read(try JSONSerialization.data(withJSONObject: object), filename: "k.json")
        #expect(single.recipes.isEmpty)
        #expect(single.failures == [ImportFailure(name: "kasespatzle", reason: .noTitle)])
        let schema = try ImportFile.read(Data(#"[{"@type":"Recipe","name":""},{"@type":"Recipe","name":"Tee"}]"#.utf8), filename: "s.json")
        #expect(schema.recipes.map(\.input.title) == ["Tee"])
        #expect(schema.failures == [ImportFailure(name: "s.json", reason: .noTitle)])
    }

    @Test func plainJSONFiles() throws {
        #expect(try ImportFile.read(try fixture("mealie-snake", "json"), filename: "r.json").recipes.map(\.input.title) == ["Käsespätzle"])
        #expect(try ImportFile.read(try fixture("schema-array", "json"), filename: "r.json").recipes.count == 2)
    }

    @Test func unknownFormat() {
        #expect(throws: ImportError.unknownFormat) { try ImportFile.read(Data("hello".utf8), filename: "notes.txt") }
        #expect(throws: ImportError.unknownFormat) { try ImportFile.read(Data("{\"a\":1}".utf8), filename: "a.json") }
    }
}
