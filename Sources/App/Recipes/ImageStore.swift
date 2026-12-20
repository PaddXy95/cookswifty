import Foundation
import Vapor

/// The accepted image formats.
enum ImageKind: Sendable, Equatable {
    case jpeg, png, webp

    /// The file extension.
    var fileExtension: String {
        switch self {
        case .jpeg: "jpg"
        case .png: "png"
        case .webp: "webp"
        }
    }

    /// The media type served for the extension.
    static func mediaType(forExtension ext: String) -> HTTPMediaType? {
        switch ext {
        case "jpg": .jpeg
        case "png": .png
        case "webp": HTTPMediaType(type: "image", subType: "webp")
        default: nil
        }
    }
}

/// Recipe images as files on the data volume (`<DATA_DIR>/images/<uuid>.<ext>`), never in the database.
struct ImageStore: Sendable {
    /// At most 10 MB.
    static let maxBytes = 10_485_760
    let directory: URL

    /// Creates the store; the folder is created when missing.
    /// - Parameter directory: The images folder.
    /// At most this many pending images (URL imports not saved yet) …
    var maxPendingFiles = 200
    /// … and this many bytes of them, so URL imports cannot fill the disk.
    var maxPendingBytes = 500 * 1_024 * 1_024

    init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// Images of a URL import that was not saved yet (`<images>/pending`), kept at most an hour.
    var pendingDirectory: URL { directory.appendingPathComponent("pending", isDirectory: true) }

    /// The format by the first bytes (not the file name): JPEG `FF D8 FF`, PNG signature, WebP `RIFF….WEBP`.
    /// - Parameter data: The file content.
    /// - Returns: The kind, or nil for anything else.
    static func kind(of data: Data) -> ImageKind? {
        let bytes = [UInt8](data.prefix(12))
        if bytes.starts(with: [0xFF, 0xD8, 0xFF]) { return .jpeg }
        if bytes.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) { return .png }
        if bytes.count == 12, bytes.starts(with: Array("RIFF".utf8)), Array(bytes[8..<12]) == Array("WEBP".utf8) { return .webp }
        return nil
    }

    /// Whether a name is one this store creates: a lower-case UUID with `jpg`, `png` or `webp`.
    /// - Parameter name: The file name.
    /// - Returns: `true` for a valid name.
    static func isValidName(_ name: String) -> Bool {
        let parts = name.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, ["jpg", "png", "webp"].contains(String(parts[1])),
              let uuid = UUID(uuidString: String(parts[0])) else { return false }
        return uuid.uuidString.lowercased() == String(parts[0])
    }

    /// Stores an image.
    /// - Parameters:
    ///   - data: The file content.
    ///   - texts: For the error messages.
    /// - Returns: The new file name.
    /// - Throws: 413 above 10 MB, 422 for an unknown format, file errors.
    func save(_ data: Data, texts: Texts) throws -> String {
        try write(data, to: directory, texts: texts)
    }

    /// Stores an image of a URL import until the recipe is saved; same checks as `save`.
    /// - Parameters:
    ///   - data: The file content.
    ///   - texts: For the error messages.
    /// - Returns: The new file name.
    /// - Throws: 413, 422, file errors.
    /// - Throws: also 507 when the pending images reach `maxPendingFiles` or `maxPendingBytes`.
    func saveTemporary(_ data: Data, texts: Texts) throws -> String {
        try FileManager.default.createDirectory(at: pendingDirectory, withIntermediateDirectories: true)
        let files = (try? FileManager.default.contentsOfDirectory(at: pendingDirectory, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        let bytes = files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
        guard files.count < maxPendingFiles, bytes + data.count <= maxPendingBytes else {
            throw Abort(.insufficientStorage, reason: texts.noteImageMissing)
        }
        return try write(data, to: pendingDirectory, texts: texts)
    }

    /// Moves a pending image to the recipe images.
    /// - Parameter name: The pending file's name, as the form sent it.
    /// - Returns: The name, or nil when it is invalid or no longer there.
    func claimTemporary(_ name: String) -> String? {
        guard Self.isValidName(name) else { return nil }
        do {
            try FileManager.default.moveItem(at: pendingDirectory.appendingPathComponent(name), to: directory.appendingPathComponent(name))
            return name
        } catch {
            return nil
        }
    }

    /// The file of a valid pending name.
    func temporaryURL(_ name: String) -> URL? {
        Self.isValidName(name) ? pendingDirectory.appendingPathComponent(name) : nil
    }

    /// Removes pending images older than the given age.
    /// - Parameters:
    ///   - age: The age in seconds.
    ///   - now: The current time.
    /// - Returns: How many were removed.
    @discardableResult
    func deleteTemporary(olderThan age: TimeInterval, now: Date) -> Int {
        let files = (try? FileManager.default.contentsOfDirectory(at: pendingDirectory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        var removed = 0
        for file in files {
            let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if modified < now.addingTimeInterval(-age), (try? FileManager.default.removeItem(at: file)) != nil { removed += 1 }
        }
        return removed
    }

    private func write(_ data: Data, to folder: URL, texts: Texts) throws -> String {
        guard data.count <= Self.maxBytes else { throw Abort(.payloadTooLarge, reason: texts.imageTooLarge) }
        guard let kind = Self.kind(of: data) else { throw Abort(.unprocessableEntity, reason: texts.imageInvalid) }
        let name = "\(UUID().uuidString.lowercased()).\(kind.fileExtension)"
        try data.write(to: folder.appendingPathComponent(name), options: .atomic)
        return name
    }

    /// Removes an image; unknown or invalid names are ignored.
    /// - Parameter name: The file name.
    func delete(_ name: String) {
        guard let url = url(name) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// The file of a valid name.
    /// - Parameter name: The file name.
    /// - Returns: The URL, or nil for an invalid name.
    func url(_ name: String) -> URL? {
        Self.isValidName(name) ? directory.appendingPathComponent(name) : nil
    }
}

extension Application {
    private struct ImageStoreKey: StorageKey { typealias Value = ImageStore }

    /// The image store under `<DATA_DIR>/images`.
    var images: ImageStore {
        get {
            guard let store = storage[ImageStoreKey.self] else { fatalError("ImageStore not configured") }
            return store
        }
        set { storage[ImageStoreKey.self] = newValue }
    }
}

/// `GET /images/:name` for signed-in users.
struct ImageController {
    func register(on routes: any RoutesBuilder) {
        routes.get("images", ":name", use: image)
        routes.get("images", "pending", ":name", use: pendingImage)
    }

    func image(req: Request) async throws -> Response {
        try serve(req.application.images.url(try req.parameters.require("name")))
    }

    func pendingImage(req: Request) async throws -> Response {
        try serve(req.application.images.temporaryURL(try req.parameters.require("name")))
    }

    private func serve(_ url: URL?) throws -> Response {
        guard let url, let data = FileManager.default.contents(atPath: url.path),
              let type = ImageKind.mediaType(forExtension: url.pathExtension) else { throw Abort(.notFound) }
        var headers = HTTPHeaders()
        headers.contentType = type
        headers.replaceOrAdd(name: .cacheControl, value: "private, max-age=31536000, immutable")
        headers.replaceOrAdd(name: "X-Content-Type-Options", value: "nosniff")
        return Response(status: .ok, headers: headers, body: .init(data: data))
    }
}
