@testable import App
import Fluent
import Foundation
import NIOCore

/// The JSON object of a response body.
func jsonObject(_ body: ByteBuffer) -> [String: Any]? {
    try? JSONSerialization.jsonObject(with: Data(body.readableBytesView)) as? [String: Any]
}

/// The JSON array of a response body.
func jsonArray(_ body: ByteBuffer) -> [[String: Any]]? {
    try? JSONSerialization.jsonObject(with: Data(body.readableBytesView)) as? [[String: Any]]
}

import Vapor
import VaporTesting

extension HTTPHeaders {
    /// A bearer token header for the App API.
    static func bearer(_ token: String) -> HTTPHeaders { ["Authorization": "Bearer \(token)"] }
}

/// A user with a device token, for API tests.
func apiToken(_ app: Application, subject: String = "api-user", name: String = "Anna", isAdmin: Bool = false) async throws -> (token: String, user: User) {
    let user = try await createUser(app, subject: subject, name: name, isAdmin: isAdmin)
    let (token, _) = try await APITokenService(db: app.db, texts: .de).issue(userID: try user.requireID(), name: "Test-iPhone")
    return (token, user)
}

/// Sends an App API request with a JSON or binary body and returns status and body.
func apiSend(_ app: Application, _ method: HTTPMethod, _ path: String, token: String, json: Any? = nil,
             bytes: Data? = nil) async throws -> (status: HTTPStatus, body: ByteBuffer) {
    var result: (HTTPStatus, ByteBuffer) = (.internalServerError, ByteBuffer())
    var headers = HTTPHeaders.bearer(token)
    var buffer: ByteBuffer?
    if let json {
        headers.contentType = .json
        buffer = ByteBuffer(bytes: Array(try JSONSerialization.data(withJSONObject: json)))
    } else if let bytes {
        headers.contentType = HTTPMediaType(type: "application", subType: "octet-stream")
        buffer = ByteBuffer(bytes: Array(bytes))
    }
    try await app.testing().test(method, path, headers: headers, body: buffer) { res async in result = (res.status, res.body) }
    return (result.0, result.1)
}
