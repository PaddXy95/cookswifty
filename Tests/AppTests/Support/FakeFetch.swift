@testable import App
import Foundation
import NIOConcurrencyHelpers

/// Resolves host names from a fixed table; unknown hosts get a public address.
final class FakeResolver: HostResolver, @unchecked Sendable {
    private let table = NIOLockedValueBox<[String: [String]]>([:])

    func set(_ host: String, _ addresses: [String]) { table.withLockedValue { $0[host] = addresses } }

    func addresses(for host: String) async throws -> [String] {
        if let ip = table.withLockedValue({ $0[host] }) { return ip }
        if host.first?.isNumber == true || host.contains(":") { return [host] }
        return ["93.184.216.34"]
    }
}

/// Answers GET requests from a fixed table and records them.
final class FakeGetter: HTTPGetter, @unchecked Sendable {
    private struct State {
        var answers: [String: FetchResponse] = [:]
        var requests: [String] = []
    }
    private let state = NIOLockedValueBox(State())

    var requests: [String] { state.withLockedValue { $0.requests } }
    private let wait = NIOLockedValueBox<Duration>(.zero)
    /// How long each answer takes.
    var delay: Duration {
        get { wait.withLockedValue { $0 } }
        set { wait.withLockedValue { $0 = newValue } }
    }

    func set(_ url: String, status: UInt = 200, headers: [String: String] = [:], body: Data = Data()) {
        state.withLockedValue { $0.answers[url] = FetchResponse(status: status, headers: headers, body: body) }
    }

    func set(_ url: String, html: String) {
        set(url, headers: ["content-type": "text/html; charset=utf-8"], body: Data(html.utf8))
    }

    func get(_ url: URL, maxBytes: Int) async throws -> FetchResponse {
        let answer = state.withLockedValue { state -> FetchResponse? in
            state.requests.append(url.absoluteString)
            return state.answers[url.absoluteString]
        }
        if delay > .zero { try await Task.sleep(for: delay) }
        guard let answer else { return FetchResponse(status: 404, headers: [:], body: Data()) }
        guard answer.body.count <= maxBytes else { throw FetchError.tooLarge }
        return answer
    }
}
