import CookSwiftyClient
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

/// Answers requests from a fixed table of paths and records them.
final class FakeTransport: ClientTransport, @unchecked Sendable {
    var answers: [String: String] = [:]
    var requests: [HTTPRequest] = []

    func send(_ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String) async throws -> (HTTPResponse, HTTPBody?) {
        requests.append(request)
        let path = request.path?.split(separator: "?").first.map(String.init) ?? ""
        guard let json = answers[path] else { return (HTTPResponse(status: .notFound), nil) }
        var response = HTTPResponse(status: .ok)
        response.headerFields[.contentType] = "application/json"
        return (response, HTTPBody(json))
    }
}

@Suite struct ClientRoundTripTests {
    @Test func versionAndRecipesThroughTheClient() async throws {
        let transport = FakeTransport()
        transport.answers["/v1/version"] = #"{"server":"0.2.0","api":"1"}"#
        transport.answers["/v1/recipes"] = #"{"items":[{"id":"0F2B4D63-8E57-4E0A-9C5B-3B1E2D4F5A6B","title":"Brot","createdAt":"2026-12-20T10:00:00Z","myStars":4}],"nextCursor":"bzo1MA"}"#
        let client = Client(serverURL: URL(string: "https://recipes.example/api")!, transport: transport)
        let version = try await client.getVersion().ok.body.json
        #expect(version.api == "1")
        let page = try await client.listRecipes(query: .init(q: "brot", sort: .title, limit: 50)).ok.body.json
        #expect(page.items.first?.title == "Brot")
        #expect(page.items.first?.myStars == 4)
        #expect(page.nextCursor == "bzo1MA")
        let query = transport.requests.last?.path ?? ""
        #expect(query.contains("q=brot") && query.contains("sort=title") && query.contains("limit=50"))
    }
}
