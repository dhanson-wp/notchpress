import Foundation
@testable import NPAI
import NPCore

/// A captured request, with its body read from the stream URLSession hands to URLProtocol.
struct CapturedRequest: Sendable {
    var method: String
    var url: URL
    var headers: [String: String]
    var body: Data

    var json: [String: Any] { (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:] }
    func header(_ name: String) -> String? { headers.first { $0.key.lowercased() == name.lowercased() }?.value }
}

struct StubResponse: Sendable {
    var status: Int = 200
    var headers: [String: String] = ["Content-Type": "application/json"]
    var body: Data = Data()
    var error: URLError?

    static func json(_ object: Any, status: Int = 200, headers: [String: String] = [:]) -> StubResponse {
        var h = ["Content-Type": "application/json"]
        h.merge(headers) { $1 }
        return StubResponse(status: status, headers: h, body: try! JSONSerialization.data(withJSONObject: object))
    }
    static func failure(_ code: URLError.Code) -> StubResponse { StubResponse(error: URLError(code)) }
}

/// Routes requests from a session to a per-session handler, so parallel tests don't share state.
final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (CapturedRequest) -> StubResponse
    private static let lock = NSLock()
    nonisolated(unsafe) private static var handlers: [String: Handler] = [:]
    nonisolated(unsafe) private static var captured: [String: [CapturedRequest]] = [:]

    static func session(_ handler: @escaping Handler) -> (URLSession, String) {
        let id = UUID().uuidString
        lock.withLock { handlers[id] = handler; captured[id] = [] }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        config.httpAdditionalHeaders = ["X-Stub-ID": id]
        return (URLSession(configuration: config), id)
    }

    static func requests(_ id: String) -> [CapturedRequest] { lock.withLock { captured[id] ?? [] } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let id = request.value(forHTTPHeaderField: "X-Stub-ID") ?? ""
        var body = request.httpBody ?? Data()
        if body.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            var buf = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let n = stream.read(&buf, maxLength: buf.count)
                if n <= 0 { break }
                body.append(buf, count: n)
            }
            stream.close()
        }
        let cap = CapturedRequest(method: request.httpMethod ?? "GET", url: request.url!,
                                  headers: request.allHTTPHeaderFields ?? [:], body: body)
        let handler = Self.lock.withLock { () -> Handler? in
            Self.captured[id, default: []].append(cap)
            return Self.handlers[id]
        }
        let response = handler?(cap) ?? StubResponse(status: 500)
        if let error = response.error {
            client?.urlProtocol(self, didFailWithError: error)
            return
        }
        let http = HTTPURLResponse(url: request.url!, statusCode: response.status, httpVersion: "HTTP/1.1", headerFields: response.headers)!
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: response.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

/// A provider that returns canned replies and records requests.
final class StubProvider: AIProvider, @unchecked Sendable {
    private let lock = NSLock()
    private var replies: [String]
    private(set) var requests: [AIRequest] = []
    init(_ replies: String...) { self.replies = replies }
    func complete(_ request: AIRequest) async throws -> String {
        lock.withLock {
            requests.append(request)
            return replies.isEmpty ? "" : replies.removeFirst()
        }
    }
    var lastRequest: AIRequest? { lock.withLock { requests.last } }
}

/// An in-memory host for MCP tests.
actor FakeHost: MCPToolHost {
    var sites: [Site]
    var drafts: [UUID: Draft] = [:]
    var publishOutcome: MCPPublishOutcome = .waitingForApproval
    var published: [UUID] = []
    var media: [(UUID, MCPMediaSource, String?, String?)] = []
    var terms: [String] = ["swift", "swiftui", "wordpress"]

    init(sites: [Site]) { self.sites = sites }

    func listSites() async throws -> [Site] { sites }
    func listDrafts() async throws -> [Draft] { Array(drafts.values) }
    func draft(id: UUID) async throws -> Draft? { drafts[id] }
    func saveDraft(_ draft: Draft) async throws -> Draft { drafts[draft.id] = draft; return draft }
    func attachMedia(draftID: UUID, source: MCPMediaSource, alt: String?, caption: String?) async throws -> Draft {
        guard var d = drafts[draftID] else { throw MCPHostError.notFound("No such draft.") }
        media.append((draftID, source, alt, caption))
        let name: String
        switch source { case .file(let u), .remote(let u): name = u.lastPathComponent }
        d.media.append(MediaAttachment(kind: .image, filename: name, mimeType: "image/jpeg", alt: alt ?? "", caption: caption ?? ""))
        drafts[draftID] = d
        return d
    }
    func requestPublish(draftID: UUID) async throws -> MCPPublishOutcome { published.append(draftID); return publishOutcome }
    func searchTerms(siteID: UUID, taxonomy: String, query: String) async throws -> [String] {
        terms.filter { query.isEmpty || $0.contains(query.lowercased()) }
    }
    func setOutcome(_ o: MCPPublishOutcome) { publishOutcome = o }
}

enum Fixtures {
    static func site(name: String = "Derek's Blog", url: String = "https://example.com", social: Bool = true, newsletter: Bool = true) -> Site {
        var caps = SiteCapabilities()
        caps.postFormats = [.standard, .status, .link, .quote, .image]
        caps.taxonomies = [
            TaxonomyInfo(slug: "category", name: "Categories", restBase: "categories", hierarchical: true),
            TaxonomyInfo(slug: "post_tag", name: "Tags", restBase: "tags", hierarchical: false),
            TaxonomyInfo(slug: "place", name: "Places", restBase: "places", hierarchical: false),
        ]
        caps.hasJetpackSocial = social
        caps.hasNewsletter = newsletter
        return Site(name: name, url: URL(string: url)!, kind: .selfHosted, capabilities: caps)
    }
}

extension JSONValue {
    /// Parses test literals written as JSON text.
    static func parse(_ s: String) -> JSONValue { JSONValue.decode(Data(s.utf8))! }
}
