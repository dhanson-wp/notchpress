import Foundation

/// Sends requests with `URLSession`, reading at most `ActorDiscovery.maxBytes` of each body
/// and giving up after `ActorDiscovery.timeout` seconds.
public struct URLSessionTransport: FediverseTransport {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        var request = request
        request.timeoutInterval = min(request.timeoutInterval, ActorDiscovery.timeout)
        let finished = request
        return try await withThrowingTaskGroup(of: (Data, HTTPURLResponse).self) { group in
            group.addTask { try await self.fetch(finished) }
            group.addTask {
                try await Task.sleep(for: .seconds(ActorDiscovery.timeout))
                throw URLError(.timedOut)
            }
            defer { group.cancelAll() }
            return try await group.next()!
        }
    }

    private func fetch(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            bytes.task.cancel()
            throw URLError(.badServerResponse)
        }
        var data = Data()
        data.reserveCapacity(min(Int(response.expectedContentLength > 0 ? response.expectedContentLength : 65_536), ActorDiscovery.maxBytes))
        for try await byte in bytes {
            data.append(byte)
            if data.count >= ActorDiscovery.maxBytes { break }
        }
        bytes.task.cancel()
        return (data, http)
    }
}

/// What a request asks for. The raw value is the `Accept` header.
enum AcceptKind: String, Sendable {
    case activity = #"application/activity+json, application/ld+json; profile="https://www.w3.org/ns/activitystreams""#
    case html = "text/html,application/xhtml+xml;q=0.9,*/*;q=0.8"
    case webfinger = "application/jrd+json, application/json;q=0.9"
    case feed = "application/rss+xml, application/atom+xml, application/xml;q=0.9, text/xml;q=0.8, */*;q=0.5"
}

/// One answered request.
struct Reply: Sendable {
    var data: Data
    var status: Int
    var contentType: String
    /// The address that answered, after redirects.
    var url: URL

    var ok: Bool { (200..<300).contains(status) }

    private var firstByte: UInt8? { data.first { !($0 == 0x20 || $0 == 0x09 || $0 == 0x0A || $0 == 0x0D || $0 == 0xEF || $0 == 0xBB || $0 == 0xBF) } }

    var isJSON: Bool { contentType.contains("json") || firstByte == UInt8(ascii: "{") }

    var isHTML: Bool {
        if contentType.contains("html") { return true }
        guard !isJSON, firstByte == UInt8(ascii: "<") else { return false }
        let head = text.prefix(512).lowercased()
        return head.contains("<!doctype html") || head.contains("<html")
    }

    var text: String { Parsing.decode(data) }

    /// The body as a JSON object, when it is one.
    func object() -> [String: Any]? {
        guard ok, isJSON else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}

/// Sends requests for one discovery and enforces its limits: http and https only, no repeat of the
/// same address with the same `Accept`, and at most `ActorDiscovery.maxRequests` in all.
/// Used from one task at a time.
final class Fetcher {
    enum Outcome {
        case reply(Reply)
        /// The request never got an answer (no connection, timeout, and so on).
        case failed
        /// Not sent: a bad scheme, or the budget ran out.
        case skipped
    }

    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) NotchPress"

    private let transport: any FediverseTransport
    private let limit: Int
    private var cache: [String: Outcome] = [:]
    private(set) var sent = 0

    init(transport: any FediverseTransport, limit: Int = ActorDiscovery.maxRequests) {
        self.transport = transport
        self.limit = limit
    }

    var exhausted: Bool { sent >= limit }

    /// The reply already on hand for this address and `Accept`, without sending anything.
    func cached(_ url: URL, _ accept: AcceptKind) -> Reply? {
        if case .reply(let r) = cache[Self.key(url, accept)] { return r }
        return nil
    }

    func fetch(_ url: URL, _ accept: AcceptKind) async -> Outcome {
        guard Parsing.isWeb(url) else { return .skipped }
        let key = Self.key(url, accept)
        if let hit = cache[key] { return hit }
        // The one place the request cap is enforced.
        guard sent < limit else { return .skipped }
        sent += 1

        var request = URLRequest(url: url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: ActorDiscovery.timeout)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(accept.rawValue, forHTTPHeaderField: "Accept")
        let outcome: Outcome
        do {
            let (data, response) = try await transport.send(request)
            let type = (response.value(forHTTPHeaderField: "Content-Type") ?? response.mimeType ?? "").lowercased()
            outcome = .reply(Reply(data: data.prefix(ActorDiscovery.maxBytes), status: response.statusCode,
                                   contentType: type, url: response.url ?? url))
        } catch {
            outcome = .failed
        }
        cache[key] = outcome
        return outcome
    }

    func get(_ url: URL, _ accept: AcceptKind) async -> Reply? {
        if case .reply(let r) = await fetch(url, accept) { return r }
        return nil
    }

    private static func key(_ url: URL, _ accept: AcceptKind) -> String {
        "\(accept)|\(url.absoluteString)"
    }
}
