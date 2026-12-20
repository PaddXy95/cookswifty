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
