import Foundation
@testable import NPFediverse

/// Answers requests from canned replies, matched by address (percent-encoding ignored) and,
/// optionally, by a piece of the `Accept` header. Records every request. No network.
final class StubTransport: FediverseTransport, @unchecked Sendable {
    struct Reply: Sendable {
        var status = 200
        var contentType = "application/json"
        var body = Data()
        /// Fails at the transport level instead of answering.
        var failure: URLError.Code?

        static func json(_ text: String, status: Int = 200, type: String = "application/activity+json") -> Reply {
            Reply(status: status, contentType: type, body: Data(text.utf8))
        }
        static func html(_ text: String, status: Int = 200) -> Reply {
            Reply(status: status, contentType: "text/html; charset=UTF-8", body: Data(text.utf8))
        }
        static func xml(_ text: String, type: String = "application/rss+xml; charset=UTF-8") -> Reply {
            Reply(status: 200, contentType: type, body: Data(text.utf8))
        }
        static let notFound = Reply(status: 404, contentType: "text/html", body: Data("Not found".utf8))
        static func fail(_ code: URLError.Code = .cannotFindHost) -> Reply { Reply(failure: code) }
    }

    struct Seen: Sendable, Equatable {
        var url: String
        var accept: String
    }

    private struct Route {
        var url: String
        var acceptContains: String?
        var reply: Reply
    }

    private let lock = NSLock()
    private var routes: [Route] = []
    private var seen: [Seen] = []
    private let fallback: @Sendable (URL, String) -> Reply

    init(fallback: @escaping @Sendable (URL, String) -> Reply = { _, _ in .notFound }) {
        self.fallback = fallback
    }

    static func normalize(_ s: String) -> String { s.removingPercentEncoding ?? s }

    /// Routes added later win over earlier ones, and routes with an `Accept` match win over those without.
    func on(_ url: String, accept: String? = nil, _ reply: Reply) {
        lock.withLock { routes.append(Route(url: Self.normalize(url), acceptContains: accept, reply: reply)) }
    }

    var requests: [Seen] { lock.withLock { seen } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = request.url!
        let accept = request.value(forHTTPHeaderField: "Accept") ?? ""
        let key = Self.normalize(url.absoluteString)
        let reply = lock.withLock { () -> Reply in
            seen.append(Seen(url: key, accept: accept))
            let matches = routes.reversed().filter { $0.url == key && ($0.acceptContains.map { accept.contains($0) } ?? true) }
            return (matches.first { $0.acceptContains != nil } ?? matches.first)?.reply ?? fallback(url, accept)
        }
        if let code = reply.failure { throw URLError(code) }
        let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": reply.contentType])!
        return (reply.body, response)
    }
}
