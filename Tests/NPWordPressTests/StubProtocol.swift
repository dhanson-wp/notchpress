import Foundation
import NPCore
@testable import NPWordPress

/// A canned reply for one request.
struct StubResponse: Sendable {
    var status: Int = 200
    var body: Data = Data("{}".utf8)
    var failure: URLError.Code?
    var headers: [String: String] = [:]

    static func json(_ text: String, status: Int = 200) -> StubResponse { .init(status: status, body: Data(text.utf8)) }
    static func fail(_ code: URLError.Code) -> StubResponse { .init(failure: code) }
}

/// A request as the stub saw it.
struct SeenRequest: Sendable {
    var method: String
    var url: URL
    var headers: [String: String]
    var body: Data?
    var bodyJSON: JSONValue? { body.flatMap { try? JSONDecoder().decode(JSONValue.self, from: $0) } }
}

/// Routes requests to a handler. Each session gets its own id, carried in a header,
/// so tests can run in parallel.
final class StubProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (SeenRequest) -> StubResponse
    private static let lock = NSLock()
    nonisolated(unsafe) private static var handlers: [String: Handler] = [:]
    nonisolated(unsafe) private static var seen: [String: [SeenRequest]] = [:]
    static let header = "X-Stub-Session"

    static func register(_ id: String, _ handler: @escaping Handler) {
        lock.withLock { handlers[id] = handler; seen[id] = [] }
    }
    static func requests(_ id: String) -> [SeenRequest] { lock.withLock { seen[id] ?? [] } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let id = request.value(forHTTPHeaderField: Self.header) ?? ""
        var body = request.httpBody
        if body == nil, let stream = request.httpBodyStream {
            body = Self.read(stream)
        }
        var headers = request.allHTTPHeaderFields ?? [:]
        headers.removeValue(forKey: Self.header)
        let seenRequest = SeenRequest(method: request.httpMethod ?? "GET", url: request.url!, headers: headers, body: body)
        let handler = Self.lock.withLock { () -> Handler? in
            Self.seen[id, default: []].append(seenRequest)
            return Self.handlers[id]
        }
        let reply = handler?(seenRequest) ?? .json(#"{"code":"rest_no_route","message":"No route","data":{"status":404}}"#, status: 404)
        if let code = reply.failure {
            client?.urlProtocol(self, didFailWithError: URLError(code))
            return
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "application/json"].merging(reply.headers) { $1 })!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: reply.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static func read(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let n = stream.read(&buffer, maxLength: buffer.count)
            if n <= 0 { break }
            data.append(buffer, count: n)
        }
        return data
    }
}

/// A stubbed session plus a way to read back what was sent.
struct Stub {
    let id = UUID().uuidString
    let session: URLSession

    init(_ handler: @escaping StubProtocol.Handler) {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        config.httpAdditionalHeaders = [StubProtocol.header: id]
        session = URLSession(configuration: config)
        StubProtocol.register(id, handler)
    }

    /// Answers by matching `METHOD path-suffix` against the URL (path plus `rest_route`).
    init(routes: [String: StubResponse]) {
        self.init { req in
            let route = Stub.route(of: req.url)
            for (key, reply) in routes.sorted(by: { $0.key.count > $1.key.count }) {
                let parts = key.split(separator: " ", maxSplits: 1).map(String.init)
                if parts[0] == req.method, route.hasSuffix(parts[1]) { return reply }
            }
            return .json(#"{"code":"rest_no_route","message":"No route was found.","data":{"status":404}}"#, status: 404)
        }
    }

    var requests: [SeenRequest] { StubProtocol.requests(id) }

    static func route(of url: URL) -> String {
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        if let rr = comps?.queryItems?.first(where: { $0.name == "rest_route" })?.value { return rr }
        var path = comps?.path ?? ""
        while path.hasSuffix("/") && path.count > 1 { path.removeLast() }
        return path
    }
}

enum Fixtures {
    static let selfHosted = Site(name: "Example", url: URL(string: "https://example.com")!, kind: .selfHosted,
                                 apiRoot: URL(string: "https://example.com/wp-json/")!, username: "derek")
    static let restRoute = Site(name: "Plain", url: URL(string: "https://plain.example")!, kind: .selfHosted,
                                apiRoot: URL(string: "https://plain.example/?rest_route=/")!, username: "derek")
    static let wpcom = Site(name: "Dot com", url: URL(string: "https://dotcom.blog")!, kind: .wpcom,
                            wpcomSiteID: 12345, accountID: "acct")
    static let appPassword = SiteCredential.applicationPassword(username: "derek", password: "abcd efgh ijkl")
    static let token = SiteCredential.bearer(token: "tok-123")

    static func client(_ site: Site = selfHosted, _ stub: Stub, credential: SiteCredential? = nil) -> WordPressClient {
        WordPressClient(site: site, credential: credential ?? (site.kind == .wpcom ? token : appPassword), session: stub.session)
    }
}
