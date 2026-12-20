import Fluent
import HTTPTypes
import OpenAPIRuntime

/// Caps request bodies per operation (JSON 1 MB, image and file uploads more), counting the bytes actually received.
struct BodyLimitMiddleware: ServerMiddleware {
    static let defaultLimit = 1_024 * 1_024
    /// Larger limits by operation ID.
    static let limits: [String: Int] = ["putRecipeImage": 12 * 1_024 * 1_024, "importFile": 200 * 1_024 * 1_024,
                                        "createToken": 16 * 1_024]
    /// Operations that work without a token; every other one is refused before its body is read.
    static let publicOperations: Set<String> = ["getVersion", "createToken"]
    let texts: Texts

    func intercept(
        _ request: HTTPRequest, body: HTTPBody?, metadata: ServerRequestMetadata, operationID: String,
        next: @Sendable (HTTPRequest, HTTPBody?, ServerRequestMetadata) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        guard let body else { return try await next(request, nil, metadata) }
        // Nobody without a valid token gets the server to buffer and decode a body.
        if !Self.publicOperations.contains(operationID), APIContext.current?.user == nil { throw APIError.unauthorized(texts) }
        let limit = Self.limits[operationID] ?? Self.defaultLimit
        if case .known(let length) = body.length, length > limit { throw APIError.tooLarge(texts) }
        let limited = HTTPBody(LimitedBytes(base: body, limit: limit, texts: texts), length: body.length,
                               iterationBehavior: body.iterationBehavior)
        return try await next(request, limited, metadata)
    }
}

/// A body that fails with `too_large` once more than `limit` bytes arrived.
struct LimitedBytes: AsyncSequence, Sendable {
    typealias Element = HTTPBody.ByteChunk
    let base: HTTPBody
    let limit: Int
    let texts: Texts

    struct AsyncIterator: AsyncIteratorProtocol {
        var base: HTTPBody.AsyncIterator
        let limit: Int
        let texts: Texts
        var count = 0

        mutating func next() async throws -> HTTPBody.ByteChunk? {
            guard let chunk = try await base.next() else { return nil }
            count += chunk.count
            guard count <= limit else { throw APIError.tooLarge(texts) }
            return chunk
        }
    }

    func makeAsyncIterator() -> AsyncIterator {
        AsyncIterator(base: base.makeAsyncIterator(), limit: limit, texts: texts)
    }
}
