import Foundation
import ZIPFoundation

/// Why an import file could not be read.
enum ImportError: Error, Equatable {
    case unknownFormat
    case tooLarge
    case unreadable
}

/// Reads an import file (spec „Was hochgeladen werden kann“): a JSON file (schema.org or Mealie, an object or a list),
/// Mealie's single-recipe ZIP (`<slug>.json` + `original.webp`) or its bulk export
/// (`recipes/<slug>/<slug>.json` + `recipes/<slug>/images/original.webp`). ZIP entries are only read into memory.
enum ImportFile {
    static let maxJSONBytes = 5 * 1_024 * 1_024
    static let maxTotalBytes = 1_024 * 1_024 * 1_024

    /// The recipes in a file.
    /// - Parameters:
    ///   - data: The file.
    ///   - filename: Its name (for the log only).
    ///   - maxTotalBytes: The largest unpacked size of the ZIP entries read.
    /// - Returns: The recipes.
    /// - Throws: `ImportError`.
    static func read(_ data: Data, filename: String, maxTotalBytes: Int = maxTotalBytes) throws -> [ImportedRecipe] {
        if data.starts(with: [0x50, 0x4B, 0x03, 0x04]) {
            return try readZip(data, maxTotalBytes: maxTotalBytes)
        }
        guard data.count <= maxJSONBytes else { throw ImportError.tooLarge }
        let found = Self.recipes(inJSON: data)
        guard !found.isEmpty else { throw ImportError.unknownFormat }
        return found
    }

    /// Recipes in one JSON document: Mealie objects and schema.org recipes, also mixed in a list.
    static func recipes(inJSON data: Data) -> [ImportedRecipe] {
        guard let value = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return [] }
        let items = value as? [Any] ?? [value]
        var result: [ImportedRecipe] = []
        var schemaRoots: [Any] = []
        for item in items {
            if let object = item as? [String: Any], MealieRecipeParser.isMealie(object) {
                if let recipe = MealieRecipeParser.recipe(from: object) { result.append(recipe) }
            } else {
                schemaRoots.append(item)
            }
        }
        return result + SchemaRecipeParser.recipes(in: schemaRoots, pageURL: nil)
    }

    private static func readZip(_ data: Data, maxTotalBytes: Int) throws -> [ImportedRecipe] {
        let archive: Archive
        do {
            archive = try Archive(data: data, accessMode: .read)
        } catch {
            throw ImportError.unreadable
        }
        var entries: [String: Entry] = [:]
        for entry in archive where entry.type == .file {
            let path = entry.path
            let parts = path.split(separator: "/", omittingEmptySubsequences: false)
            guard !path.hasPrefix("/"), !path.contains("\\"), !parts.contains(".."), !parts.contains("") else { continue }
            entries[path] = entry
        }
        var total = 0
        func extract(_ entry: Entry) throws -> Data {
            total += Int(entry.uncompressedSize)
            guard total <= maxTotalBytes else { throw ImportError.tooLarge }
            var buffer = Data()
            do {
                _ = try archive.extract(entry, skipCRC32: false) { buffer.append($0) }
            } catch {
                throw ImportError.unreadable
            }
            return buffer
        }

        var result: [ImportedRecipe] = []
        for (path, entry) in entries.sorted(by: { $0.key < $1.key }) where path.hasSuffix(".json") {
            let parts = path.split(separator: "/").map(String.init)
            let imagePath: String
            if parts.count == 1 {
                imagePath = "original.webp"
            } else if parts.count == 3, parts[0] == "recipes", parts[2] == "\(parts[1]).json" {
                imagePath = "recipes/\(parts[1])/images/original.webp"
            } else {
                continue
            }
            guard entry.uncompressedSize <= UInt64(maxJSONBytes) else { continue }
            var found = Self.recipes(inJSON: try extract(entry))
            if found.count == 1, let image = entries[imagePath] {
                found[0].imageData = try extract(image)
            }
            result += found
        }
        guard !result.isEmpty else { throw ImportError.unknownFormat }
        return result
    }
}
