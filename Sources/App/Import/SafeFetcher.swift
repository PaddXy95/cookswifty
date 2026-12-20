import AsyncHTTPClient
import Foundation
import NIOCore
import NIOHTTP1
import Vapor
#if canImport(Glibc)
import Glibc
#else
import Darwin
#endif

/// Why an external page or image could not be loaded.
enum FetchError: Error, Equatable {
    /// Not an http(s) address.
    case invalidURL
    /// The host resolves to an address in the local network or a reserved range.
    case blockedAddress
    case tooManyRedirects
    /// The answer is larger than allowed.
    case tooLarge
    case httpStatus(UInt)
    /// Network error or timeout.
    case unreachable
}

/// One HTTP answer; header names in lower case.
struct FetchResponse: Sendable, Equatable {
    let status: UInt
    let headers: [String: String]
    let body: Data
}

/// Resolves a host name to its IP addresses.
protocol HostResolver: Sendable {
    func addresses(for host: String) async throws -> [String]
}

/// One GET without following redirects.
protocol HTTPGetter: Sendable {
    func get(_ url: URL, maxBytes: Int) async throws -> FetchResponse
}

/// Loads external pages and images for the import (spec „Laden fremder Seiten“): only http(s), never an address in the
/// local network (checked before every request, also after redirects), at most 5 redirects, size limits.
///
/// The check resolves the host before the request; a host that changes its DNS answer in between (DNS rebinding) is
/// not covered.
struct SafeFetcher: Sendable {
    static let maxRedirects = 5
    let resolver: any HostResolver
    let getter: any HTTPGetter
    /// Longest time one request may take in all, also for an answer that trickles in.
    var totalTimeout: Duration = .seconds(20)

    /// Loads a URL, following redirects itself.
    /// - Parameters:
    ///   - url: The address.
    ///   - maxBytes: The largest body accepted.
    /// - Returns: The address finally loaded and its answer (status 2xx).
    /// - Throws: `FetchError`.
    func fetch(_ url: URL, maxBytes: Int) async throws -> (finalURL: URL, response: FetchResponse) {
        var current = url
        for _ in 0...Self.maxRedirects {
            try await check(current)
            let response = try await getWithTimeout(current, maxBytes: maxBytes)
            if [301, 302, 303, 307, 308].contains(response.status) {
                guard let location = response.headers["location"], let next = URL(string: location, relativeTo: current)?.absoluteURL else {
                    throw FetchError.httpStatus(response.status)
                }
                current = next
                continue
            }
            guard (200..<300).contains(response.status) else { throw FetchError.httpStatus(response.status) }
            return (current, response)
        }
        throw FetchError.tooManyRedirects
    }

    /// One GET that gives up after `totalTimeout`.
    private func getWithTimeout(_ url: URL, maxBytes: Int) async throws -> FetchResponse {
        let getter = self.getter
        let timeout = totalTimeout
        return try await withThrowingTaskGroup(of: FetchResponse.self) { group in
            group.addTask { try await getter.get(url, maxBytes: maxBytes) }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw FetchError.unreachable
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw FetchError.unreachable }
            return first
        }
    }

    /// Scheme and every resolved address must be allowed.
    private func check(_ url: URL) async throws {
        guard let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme), let host = url.host, !host.isEmpty else {
            throw FetchError.invalidURL
        }
        let bare = host.hasPrefix("[") ? String(host.dropFirst().dropLast()) : host
        let addresses: [String]
        do {
            addresses = try await resolver.addresses(for: bare)
        } catch {
            throw FetchError.unreachable
        }
        guard !addresses.isEmpty else { throw FetchError.unreachable }
        if addresses.contains(where: Self.isBlocked) { throw FetchError.blockedAddress }
    }

    /// Whether an IP address is in a range the import must not reach: loopback, private, link-local, CGNAT, multicast,
    /// reserved, unique local; IPv4-mapped IPv6 addresses count as their IPv4 address. Unparseable addresses are blocked.
    /// - Parameter ip: The address as text.
    /// - Returns: `true` when blocked.
    static func isBlocked(_ ip: String) -> Bool {
        var v4 = in_addr()
        if inet_pton(AF_INET, ip, &v4) == 1 {
            return isBlockedV4(withUnsafeBytes(of: &v4) { Array($0) })
        }
        var v6 = in6_addr()
        guard inet_pton(AF_INET6, ip, &v6) == 1 else { return true }
        let b = withUnsafeBytes(of: &v6) { Array($0) }
        // Forms that carry an IPv4 address count as that address.
        if b[0..<10].allSatisfy({ $0 == 0 }) && b[10] == 0xff && b[11] == 0xff { return isBlockedV4(Array(b[12..<16])) } // ::ffff:0:0/96
        if b[0..<12].allSatisfy({ $0 == 0 }) { return isBlockedV4(Array(b[12..<16])) }  // ::/96 (also :: and ::1)
        if b[0..<4] == [0x00, 0x64, 0xff, 0x9b], b[4..<12].allSatisfy({ $0 == 0 }) {    // 64:ff9b::/96 (NAT64)
            return isBlockedV4(Array(b[12..<16]))
        }
        if b[0] == 0x20 && b[1] == 0x02 { return isBlockedV4(Array(b[2..<6])) }       // 2002::/16 (6to4)
        if b[0..<6] == [0x00, 0x64, 0xff, 0x9b, 0x00, 0x01] { return true }             // 64:ff9b:1::/48 (local NAT64)
        if b[0..<4] == [0x20, 0x01, 0x00, 0x00] { return true }                         // 2001::/32 (Teredo)
        if b[0] == 0x01 && b[1..<8].allSatisfy({ $0 == 0 }) { return true }            // 100::/64 (discard)
        if b[0] == 0xfe && b[1] & 0xc0 == 0xc0 { return true }                         // fec0::/10 (site-local)
        if b[0] & 0xfe == 0xfc { return true }                                         // fc00::/7
        if b[0] == 0xfe && b[1] & 0xc0 == 0x80 { return true }                         // fe80::/10
        if b[0] == 0xff { return true }                                                // ff00::/8
        return false
    }

    private static func isBlockedV4(_ b: [UInt8]) -> Bool {
        switch (b[0], b[1]) {
        case (0, _), (10, _), (127, _): return true
        case (100, 64...127): return true
        case (192, 0) where b[2] == 0 || b[2] == 2: return true                      // 192.0.0.0/24, 192.0.2.0/24
        case (198, 18...19): return true                                             // 198.18.0.0/15 (benchmark, fake-IP DNS)
        case (198, 51) where b[2] == 100: return true                                // 198.51.100.0/24
        case (203, 0) where b[2] == 113: return true                                 // 203.0.113.0/24
        case (169, 254): return true
        case (172, 16...31): return true
        case (192, 168): return true
        default: return b[0] >= 224
        }
    }
}

/// `getaddrinfo` on a background thread.
struct SystemHostResolver: HostResolver {
    func addresses(for host: String) async throws -> [String] {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global().async {
                var hints = addrinfo()
                hints.ai_family = AF_UNSPEC
                #if canImport(Glibc)
                hints.ai_socktype = Int32(SOCK_STREAM.rawValue)
                #else
                hints.ai_socktype = SOCK_STREAM
                #endif
                var result: UnsafeMutablePointer<addrinfo>?
                guard getaddrinfo(host, nil, &hints, &result) == 0, let first = result else {
                    continuation.resume(throwing: FetchError.unreachable)
                    return
                }
                defer { freeaddrinfo(first) }
                var addresses: [String] = []
                var pointer: UnsafeMutablePointer<addrinfo>? = first
                while let info = pointer?.pointee {
                    var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
                    if info.ai_family == AF_INET, let addr = info.ai_addr {
                        var sin = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
                        inet_ntop(AF_INET, &sin, &buffer, socklen_t(buffer.count))
                        addresses.append(String(cString: buffer))
                    } else if info.ai_family == AF_INET6, let addr = info.ai_addr {
                        var sin6 = addr.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee.sin6_addr }
                        inet_ntop(AF_INET6, &sin6, &buffer, socklen_t(buffer.count))
                        addresses.append(String(cString: buffer))
                    }
                    pointer = info.ai_next
                }
                continuation.resume(returning: addresses)
            }
        }
    }
}

/// GET over its own `HTTPClient` that never follows redirects (SafeFetcher checks each hop).
struct AHCGetter: HTTPGetter {
    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15 CookSwifty"
    let client: HTTPClient

    /// A client with a 10 s timeout and no automatic redirects.
    static func makeClient() -> HTTPClient {
        var configuration = HTTPClient.Configuration(redirectConfiguration: .disallow,
                                                     timeout: .init(connect: .seconds(10), read: .seconds(10)))
        configuration.decompression = .enabled(limit: .ratio(20))
        return HTTPClient(eventLoopGroupProvider: .singleton, configuration: configuration)
    }

    func get(_ url: URL, maxBytes: Int) async throws -> FetchResponse {
        var request = HTTPClientRequest(url: url.absoluteString)
        request.headers.add(name: "User-Agent", value: Self.userAgent)
        request.headers.add(name: "Accept", value: "text/html,application/xhtml+xml,application/json,image/*;q=0.9,*/*;q=0.5")
        request.headers.add(name: "Accept-Language", value: "de,en;q=0.8")
        do {
            let response = try await client.execute(request, timeout: .seconds(10))
            var headers: [String: String] = [:]
            for header in response.headers { headers[header.name.lowercased()] = header.value }
            if (300..<400).contains(response.status.code) {
                return FetchResponse(status: response.status.code, headers: headers, body: Data())
            }
            let body: ByteBuffer
            do {
                body = try await response.body.collect(upTo: maxBytes)
            } catch is NIOTooManyBytesError {
                throw FetchError.tooLarge
            }
            return FetchResponse(status: response.status.code, headers: headers, body: Data(body.readableBytesView))
        } catch let error as FetchError {
            throw error
        } catch {
            throw FetchError.unreachable
        }
    }
}

extension Application {
    private struct FetcherKey: StorageKey { typealias Value = SafeFetcher }

    /// The fetcher for the import (tests replace it with fakes).
    var fetcher: SafeFetcher {
        get {
            guard let fetcher = storage[FetcherKey.self] else { fatalError("SafeFetcher not configured") }
            return fetcher
        }
        set { storage[FetcherKey.self] = newValue }
    }
}

/// Shuts the import's HTTP client down with the app.
struct HTTPClientShutdown: LifecycleHandler {
    let client: HTTPClient
    func shutdownAsync(_ application: Application) async {
        try? await client.shutdown()
    }
}
