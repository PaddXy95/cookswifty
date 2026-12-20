import Foundation
import NIOConcurrencyHelpers
import ZIPFoundation

/// Why an import file could not be read.
enum ImportError: Error, Equatable {
    case unknownFormat
    case tooLarge
    case unreadable
}

/// One part of a file that could not become a recipe (listed as „fehlerhaft“ in the summary).
struct ImportFailure: Sendable, Equatable {
    enum Reason: Sendable, Equatable {
        case noTitle
        case tooLarge
        case unreadable
    }

    /// The recipe's slug, the entry's folder or the file name.
    let name: String
    let reason: Reason
}

/// The readable recipes of a file and the parts that failed.
struct ImportBatch: Sendable {
    var recipes: [ImportedRecipe] = []
    var failures: [ImportFailure] = []
}

/// An image inside an import file, read only when the recipe is stored, so one recipe's image is in memory at a time.
struct ImageSource: Sendable, Equatable {
    /// The entry's path (identifies the image).
    let path: String
    /// Reads the image; throws `ImportError.tooLarge` above 10 MB, `.unreadable` for a damaged entry.
    let load: @Sendable () throws -> Data

    static func == (lhs: ImageSource, rhs: ImageSource) -> Bool { lhs.path == rhs.path }
}

/// Reads an import file (spec „Was hochgeladen werden kann“): a JSON file (schema.org or Mealie, an object or a list),
/// Mealie's single-recipe ZIP (`<slug>.json` + `original.webp`) or its bulk export
/// (`recipes/<slug>/<slug>.json` + `recipes/<slug>/images/original.webp`). ZIP entries are only read into memory, and
/// every limit counts the bytes actually unpacked, never the sizes the archive declares.
enum ImportFile {
    static let maxJSONBytes = 5 * 1_024 * 1_024
    static let maxTotalBytes = 1_024 * 1_024 * 1_024
    /// At most this many entries per ZIP (a Mealie export has about three per recipe).
    static let maxEntries = 20_000

    /// The recipes in a file.
    /// - Parameters:
    ///   - data: The file.
    ///   - filename: Its name (names failures of plain JSON files).
    ///   - maxTotalBytes: The most bytes unpacked from a ZIP in all.
    /// - Returns: The recipes and the parts that failed.
    /// - Throws: `ImportError.unknownFormat` when nothing in it looks like a recipe, `.tooLarge`, `.unreadable`.
    static func read(_ data: Data, filename: String, maxTotalBytes: Int = maxTotalBytes,
                     maxEntries: Int = maxEntries) throws -> ImportBatch {
        let batch: ImportBatch
        if data.starts(with: [0x50, 0x4B, 0x03, 0x04]) {
            do {
                batch = try readZip(data, maxTotalBytes: maxTotalBytes, maxEntries: maxEntries)
            } catch is BudgetExceeded {
                throw ImportError.tooLarge
            }
        } else {
            guard data.count <= maxJSONBytes else { throw ImportError.tooLarge }
            batch = recipes(inJSON: data, name: filename)
        }
        guard !batch.recipes.isEmpty || !batch.failures.isEmpty else { throw ImportError.unknownFormat }
        return batch
    }

    /// Recipes in one JSON document: Mealie objects and schema.org recipes, also mixed in a list; recipes without a
    /// title become failures (named by their slug, else `name`).
    static func recipes(inJSON data: Data, name: String) -> ImportBatch {
        guard let value = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return ImportBatch() }
        let items = value as? [Any] ?? [value]
        var batch = ImportBatch()
        var schemaRoots: [Any] = []
        for item in items {
            if let object = item as? [String: Any], MealieRecipeParser.isMealie(object) {
                if let recipe = MealieRecipeParser.recipe(from: object) {
                    batch.recipes.append(recipe)
                } else {
                    batch.failures.append(ImportFailure(name: object["slug"] as? String ?? name, reason: .noTitle))
                }
            } else {
                schemaRoots.append(item)
            }
        }
        let schema = SchemaRecipeParser.parse(schemaRoots, pageURL: nil)
        batch.recipes += schema.recipes
        batch.failures += Array(repeating: ImportFailure(name: name, reason: .noTitle), count: schema.untitled)
        return batch
    }

    /// The archive unpacks to more than its budget: the whole file is refused.
    private struct BudgetExceeded: Error {}

    /// Counts unpacked bytes across all entries of one archive.
    private final class Budget: Sendable {
        let limit: Int
        private let used = NIOLockedValueBox(0)
        init(limit: Int) { self.limit = limit }

        func take(_ count: Int) throws {
            try used.withLockedValue { used in
                guard used + count <= limit else { throw BudgetExceeded() }
                used += count
            }
        }
    }

    /// The archive is only read, by one import at a time.
    private final class SharedArchive: @unchecked Sendable {
        let archive: Archive
        let budget: Budget
        init(_ archive: Archive, budget: Budget) {
            self.archive = archive
            self.budget = budget
        }

        /// Unpacks the entry at a path.
        func extract(path: String, limit: Int) throws -> Data {
            guard let entry = archive[path] else { throw ImportError.unreadable }
            return try extract(entry, limit: limit)
        }

        /// Unpacks an entry, stopping as soon as it passes `limit` or the archive's budget.
        func extract(_ entry: Entry, limit: Int) throws -> Data {
            var buffer = Data()
            do {
                // The consumer variant returns the checksum without comparing it.
                let checksum = try archive.extract(entry, skipCRC32: false) { chunk in
                    guard buffer.count + chunk.count <= limit else { throw ImportError.tooLarge }
                    try budget.take(chunk.count)
                    buffer.append(chunk)
                }
                guard checksum == entry.checksum else { throw ImportError.unreadable }
            } catch let error as ImportError {
                throw error
            } catch let error as BudgetExceeded {
                throw error
            } catch {
                throw ImportError.unreadable
            }
            return buffer
        }
    }

    private static func readZip(_ data: Data, maxTotalBytes: Int, maxEntries: Int) throws -> ImportBatch {
        let archive: Archive
        do {
            archive = try Archive(data: data, accessMode: .read)
        } catch {
            throw ImportError.unreadable
        }
        let shared = SharedArchive(archive, budget: Budget(limit: maxTotalBytes))
        var entries: [String: Entry] = [:]
        var count = 0
        for entry in archive {
            // A tiny archive can list millions of entries; their bookkeeping alone would fill the memory.
            count += 1
            guard count <= maxEntries else { throw ImportError.tooLarge }
            guard entry.type == .file else { continue }
            let path = entry.path
            let parts = path.split(separator: "/", omittingEmptySubsequences: false)
            guard !path.hasPrefix("/"), !path.contains("\\"), !parts.contains(".."), !parts.contains("") else { continue }
            entries[path] = entry
        }

        var batch = ImportBatch()
        for (path, entry) in entries.sorted(by: { $0.key < $1.key }) where path.hasSuffix(".json") {
            let parts = path.split(separator: "/").map(String.init)
            let name: String
            let imagePath: String
            if parts.count == 1 {
                name = String(parts[0].dropLast(5))
                imagePath = "original.webp"
            } else if parts.count == 3, parts[0] == "recipes", parts[2] == "\(parts[1]).json" {
                name = parts[1]
                imagePath = "recipes/\(parts[1])/images/original.webp"
            } else {
                continue
            }
            let json: Data
            do {
                json = try shared.extract(entry, limit: maxJSONBytes)
            } catch ImportError.tooLarge {
                batch.failures.append(ImportFailure(name: name, reason: .tooLarge))
                continue
            } catch ImportError.unreadable {
                batch.failures.append(ImportFailure(name: name, reason: .unreadable))
                continue
            }
            var found = recipes(inJSON: json, name: name)
            if found.recipes.count == 1, entries[imagePath] != nil {
                found.recipes[0].image = ImageSource(path: imagePath) {
                    do {
                        return try shared.extract(path: imagePath, limit: ImageStore.maxBytes)
                    } catch is BudgetExceeded {
                        throw ImportError.tooLarge
                    }
                }
            }
            batch.recipes += found.recipes
            batch.failures += found.failures
        }
        return batch
    }
}
