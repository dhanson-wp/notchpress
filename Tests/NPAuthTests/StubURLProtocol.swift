import Foundation

/// A canned HTTP response.
struct StubResponse: Sendable {
    var status: Int = 200
    var headers: [String: String] = [:]
    var body: Data = Data()
    /// When set, the stub answers with a redirect to this URL instead.
    var redirect: URL?

    static func json(_ object: Any, status: Int = 200, headers: [String: String] = [:]) -> StubResponse {
        var h = headers; h["Content-Type"] = "application/json"
        return StubResponse(status: status, headers: h, body: try! JSONSerialization.data(withJSONObject: object))
    }

    static func html(_ s: String, status: Int = 200, headers: [String: String] = [:]) -> StubResponse {
        var h = headers; h["Content-Type"] = "text/html"
        return StubResponse(status: status, headers: h, body: Data(s.utf8))
    }

    static func redirect(to url: URL, status: Int = 301) -> StubResponse {
        StubResponse(status: status, headers: ["Location": url.absoluteString], redirect: url)
    }

    static let notFound = StubResponse.html("<h1>Not found</h1>", status: 404)
}

/// A request the stub saw, with its body read out of the stream.
struct RecordedRequest: Sendable {
    var url: URL
    var method: String
    var headers: [String: String]
    var body: Data

    var bodyString: String { String(decoding: body, as: UTF8.self) }
    var formFields: [String: String] {
        var out: [String: String] = [:]
        for pair in bodyString.split(separator: "&") {
            let kv = pair.split(separator: "=", maxSplits: 1).map { String($0).removingPercentEncoding ?? String($0) }
            if kv.count == 2 { out[kv[0]] = kv[1] }
        }
        return out
    }
}

typealias StubHandler = @Sendable (RecordedRequest) -> StubResponse

/// Routes requests to a per-test handler, picked by a header set on the test's session,
/// so tests can run in parallel without sharing state.
final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    static let header = "X-NP-Stub"
    nonisolated(unsafe) private static var handlers: [String: StubHandler] = [:]
    nonisolated(unsafe) private static var recorded: [String: [RecordedRequest]] = [:]
    private static let lock = NSLock()

    static func register(_ id: String, _ handler: @escaping StubHandler) {
        lock.withLock { handlers[id] = handler; recorded[id] = [] }
    }

    static func requests(_ id: String) -> [RecordedRequest] {
        lock.withLock { recorded[id] ?? [] }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        let id = request.value(forHTTPHeaderField: Self.header) ?? ""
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
        let rec = RecordedRequest(url: url, method: request.httpMethod ?? "GET",
                                  headers: request.allHTTPHeaderFields ?? [:], body: body)
        let handler: StubHandler? = Self.lock.withLock {
            Self.recorded[id, default: []].append(rec)
            return Self.handlers[id]
        }
        guard let handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        let stub = handler(rec)
        if stub.status < 0 {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        let response = HTTPURLResponse(url: url, statusCode: stub.status, httpVersion: "HTTP/1.1", headerFields: stub.headers)!
        if let target = stub.redirect {
            var next = request
            next.url = target
            client?.urlProtocol(self, wasRedirectedTo: next, redirectResponse: response)
            // If the redirect was refused, the 3xx response is delivered as the final one.
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: stub.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

/// An ephemeral session wired to `StubURLProtocol` with its own handler.
struct StubbedSession {
    let id = UUID().uuidString
    let session: URLSession

    init(_ handler: @escaping StubHandler) {
        StubURLProtocol.register(id, handler)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        config.httpAdditionalHeaders = [StubURLProtocol.header: id]
        session = URLSession(configuration: config)
    }

    var requests: [RecordedRequest] { StubURLProtocol.requests(id) }
}

extension StubResponse {
    /// Simulates a host that can't be reached.
    static let unreachable = StubResponse(status: -1)
}
