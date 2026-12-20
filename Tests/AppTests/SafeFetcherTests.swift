@testable import App
import Foundation
import Testing

@Suite("SafeFetcher")
struct SafeFetcherTests {
    func fetcher(_ getter: FakeGetter, resolver: FakeResolver = FakeResolver()) -> SafeFetcher {
        SafeFetcher(resolver: resolver, getter: getter)
    }

    func expectError(_ expected: FetchError, _ body: () async throws -> Void) async {
        do {
            try await body()
            Issue.record("expected \(expected)")
        } catch let error as FetchError {
            #expect(error == expected)
        } catch {
            Issue.record("unexpected \(error)")
        }
    }

    @Test func blocksPrivateAndLocalAddresses() {
        for ip in ["0.0.0.0", "10.1.2.3", "100.64.0.1", "127.0.0.1", "169.254.169.254", "172.16.0.1", "172.31.255.255",
                   "192.168.1.1", "224.0.0.1", "255.255.255.255", "::", "::1", "fd00::1", "fc00::1", "fe80::1", "ff02::1",
                   "::ffff:192.168.1.1", "::ffff:127.0.0.1"] {
            #expect(SafeFetcher.isBlocked(ip), "\(ip)")
        }
        for ip in ["8.8.8.8", "93.184.216.34", "172.32.0.1", "2606:4700::1", "::ffff:8.8.8.8"] {
            #expect(!SafeFetcher.isBlocked(ip), "\(ip)")
        }
    }

    @Test func rejectsNonHTTPSchemes() async {
        let getter = FakeGetter()
        for raw in ["file:///etc/passwd", "ftp://example.org/x", "javascript:alert(1)"] {
            await expectError(.invalidURL) { _ = try await fetcher(getter).fetch(URL(string: raw)!, maxBytes: 100) }
        }
        #expect(getter.requests.isEmpty)
    }

    @Test func fetchesPublicPage() async throws {
        let getter = FakeGetter()
        getter.set("https://example.org/r", html: "<html>ok</html>")
        let result = try await fetcher(getter).fetch(URL(string: "https://example.org/r")!, maxBytes: 1_000)
        #expect(result.finalURL.absoluteString == "https://example.org/r")
        #expect(String(decoding: result.response.body, as: UTF8.self) == "<html>ok</html>")
    }

    @Test func followsRedirectsUpToFive() async throws {
        let getter = FakeGetter()
        for i in 0..<5 { getter.set("https://example.org/\(i)", status: 302, headers: ["location": "https://example.org/\(i + 1)"]) }
        getter.set("https://example.org/5", html: "end")
        let result = try await fetcher(getter).fetch(URL(string: "https://example.org/0")!, maxBytes: 100)
        #expect(result.finalURL.absoluteString == "https://example.org/5")
        getter.set("https://example.org/5", status: 301, headers: ["location": "https://example.org/6"])
        await expectError(.tooManyRedirects) { _ = try await fetcher(getter).fetch(URL(string: "https://example.org/0")!, maxBytes: 100) }
    }

    @Test func redirectToPrivateAddressIsBlocked() async {
        let resolver = FakeResolver()
        resolver.set("intranet.local", ["192.168.1.10"])
        let getter = FakeGetter()
        getter.set("https://example.org/r", status: 302, headers: ["location": "http://intranet.local/admin"])
        await expectError(.blockedAddress) { _ = try await fetcher(getter, resolver: resolver).fetch(URL(string: "https://example.org/r")!, maxBytes: 100) }
        #expect(getter.requests == ["https://example.org/r"])
    }

    @Test func relativeLocationResolved() async throws {
        let getter = FakeGetter()
        getter.set("https://example.org/a/b", status: 303, headers: ["location": "../c?x=1"])
        getter.set("https://example.org/c?x=1", html: "c")
        let result = try await fetcher(getter).fetch(URL(string: "https://example.org/a/b")!, maxBytes: 100)
        #expect(result.finalURL.absoluteString == "https://example.org/c?x=1")
    }

    @Test func httpErrorStatus() async {
        await expectError(.httpStatus(404)) { _ = try await fetcher(FakeGetter()).fetch(URL(string: "https://example.org/none")!, maxBytes: 100) }
    }

    @Test func hostWithAnyBlockedAddressIsBlocked() async {
        let resolver = FakeResolver()
        resolver.set("mixed.example", ["93.184.216.34", "10.0.0.1"])
        await expectError(.blockedAddress) { _ = try await fetcher(FakeGetter(), resolver: resolver).fetch(URL(string: "https://mixed.example/")!, maxBytes: 100) }
    }

    @Test func localhostNameIsBlocked() async {
        let resolver = FakeResolver()
        resolver.set("localhost", ["127.0.0.1"])
        await expectError(.blockedAddress) { _ = try await fetcher(FakeGetter(), resolver: resolver).fetch(URL(string: "http://localhost:8080/")!, maxBytes: 100) }
    }

    @Test func tooLargeBody() async {
        let getter = FakeGetter()
        getter.set("https://example.org/big", body: Data(count: 2_000))
        await expectError(.tooLarge) { _ = try await fetcher(getter).fetch(URL(string: "https://example.org/big")!, maxBytes: 1_000) }
    }
}
