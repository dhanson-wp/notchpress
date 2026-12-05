import Foundation
import Network

/// Serves the MCP server over Streamable HTTP on 127.0.0.1 only.
///
/// - `POST /mcp` with a JSON-RPC body answers `application/json` (or `202` for notifications).
/// - `GET` and `DELETE /mcp` answer `405`: NotchPress has no server-initiated streams or sessions.
/// - Every request needs `Authorization: Bearer <token>`.
/// - Requests with an `Origin` or `Host` that isn't localhost are refused with `403` (DNS-rebinding protection).
public final class MCPHTTPListener: @unchecked Sendable {
    public enum ListenerError: Error, LocalizedError {
        case failed(String)
        case alreadyStarted
        public var errorDescription: String? {
            switch self {
            case .failed(let m): "The MCP listener couldn't start: \(m)"
            case .alreadyStarted: "The MCP listener is already running."
            }
        }
    }

    public let server: MCPServer
    public let path = "/mcp"
    private let token: String
    private let requestedPort: UInt16
    private let queue = DispatchQueue(label: "notchpress.mcp.http")
    private let lock = NSLock()
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: HTTPConnection] = [:]
    private var boundPort: UInt16?

    /// - Parameters:
    ///   - token: The bearer token clients must send. Never logged.
    ///   - port: `0` lets the system pick a free port; read it from `port` after `start()`.
    public init(server: MCPServer, token: String, port: UInt16 = 0) {
        self.server = server; self.token = token; self.requestedPort = port
    }

    /// The port being listened on, once started.
    public var port: UInt16? { lock.withLock { boundPort } }

    /// Starts listening and returns the bound port.
    @discardableResult
    public func start() async throws -> UInt16 {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: requestedPort) ?? .any)
        let listener: NWListener
        do { listener = try NWListener(using: params) } catch { throw ListenerError.failed(error.localizedDescription) }
        try lock.withLock {
            if self.listener != nil { throw ListenerError.alreadyStarted }
            self.listener = listener
        }
        listener.newConnectionHandler = { [weak self] conn in self?.accept(conn) }

        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<UInt16, Error>) in
            let resumed = LockedFlag()
            listener.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    let port = listener.port?.rawValue ?? 0
                    self?.lock.withLock { self?.boundPort = port }
                    if resumed.setOnce() { cont.resume(returning: port) }
                case .failed(let error):
                    if resumed.setOnce() { cont.resume(throwing: ListenerError.failed(error.localizedDescription)) }
                    self?.stop()
                case .cancelled:
                    if resumed.setOnce() { cont.resume(throwing: ListenerError.failed("cancelled")) }
                default: break
                }
            }
            listener.start(queue: queue)
        }
    }

    public func stop() {
        let (l, conns) = lock.withLock { () -> (NWListener?, [HTTPConnection]) in
            let l = listener; listener = nil; boundPort = nil
            let c = Array(connections.values); connections.removeAll()
            return (l, c)
        }
        l?.cancel()
        for c in conns { c.close() }
    }

    deinit { listener?.cancel() }

    private func accept(_ nw: NWConnection) {
        let conn = HTTPConnection(connection: nw, queue: queue) { [weak self] request in
            await self?.respond(to: request) ?? HTTPResponse(status: 500)
        } onClose: { [weak self] c in
            _ = self?.lock.withLock { self?.connections.removeValue(forKey: ObjectIdentifier(c)) }
        }
        lock.withLock { connections[ObjectIdentifier(conn)] = conn }
        conn.start()
    }

    // MARK: - Routing

    func respond(to request: HTTPRequest) async -> HTTPResponse {
        if let origin = request.headers["origin"], !Self.isLocalOrigin(origin) {
            return Self.jsonError(403, "Forbidden: requests from \(origin) aren't allowed.")
        }
        if let host = request.headers["host"], !Self.isLocalHost(host) {
            return Self.jsonError(403, "Forbidden: unexpected Host header.")
        }
        guard Self.authorized(request.headers["authorization"], token: token) else {
            var r = Self.jsonError(401, "Unauthorized: a valid bearer token is required.")
            r.headers.append(("WWW-Authenticate", "Bearer"))
            return r
        }
        let path = request.path.split(separator: "?", maxSplits: 1).first.map(String.init) ?? request.path
        guard path == self.path || path == self.path + "/" else { return Self.jsonError(404, "Not found.") }
        switch request.method {
        case "POST":
            break
        case "GET", "DELETE":
            var r = Self.jsonError(405, "Method not allowed: send JSON-RPC messages with POST.")
            r.headers.append(("Allow", "POST"))
            return r
        default:
            var r = Self.jsonError(405, "Method not allowed.")
            r.headers.append(("Allow", "POST"))
            return r
        }
        if let type = request.headers["content-type"], !type.lowercased().hasPrefix("application/json") {
            return Self.jsonError(415, "Unsupported media type: send application/json.")
        }
        let reply = await server.handleHTTP(body: request.body, headers: request.headers)
        guard let body = reply.body else { return HTTPResponse(status: reply.status) }
        return HTTPResponse(status: reply.status, headers: [("Content-Type", "application/json")], body: body)
    }

    static func jsonError(_ status: Int, _ message: String) -> HTTPResponse {
        let code = status == 400 ? RPCCode.invalidRequest : -32000
        let body = RPC.error(id: nil, code: code, message: message).encoded()
        return HTTPResponse(status: status, headers: [("Content-Type", "application/json")], body: body)
    }

    static func authorized(_ header: String?, token: String) -> Bool {
        guard let header, header.count > 7, header.prefix(7).lowercased() == "bearer " else { return false }
        let given = Array(header.dropFirst(7).trimmingCharacters(in: .whitespaces).utf8)
        let expected = Array(token.utf8)
        guard given.count == expected.count, !expected.isEmpty else { return false }
        var diff: UInt8 = 0
        for i in 0..<expected.count { diff |= given[i] ^ expected[i] } // constant time
        return diff == 0
    }

    static let localHostnames: Set<String> = ["localhost", "127.0.0.1", "[::1]", "::1"]

    static func isLocalOrigin(_ origin: String) -> Bool {
        guard let url = URL(string: origin), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host(percentEncoded: false)?.lowercased() else { return false }
        return localHostnames.contains(host) || localHostnames.contains("[\(host)]")
    }

    static func isLocalHost(_ hostHeader: String) -> Bool {
        var h = hostHeader.lowercased()
        if h.hasPrefix("[") { // [::1]:port
            if let end = h.firstIndex(of: "]") { h = String(h[...end]) }
        } else if let colon = h.lastIndex(of: ":") {
            h = String(h[..<colon])
        }
        return localHostnames.contains(h)
    }
}

/// One keep-alive TCP connection. All state changes happen on the listener's queue.
final class HTTPConnection: @unchecked Sendable {
    private let connection: NWConnection
    private let queue: DispatchQueue
    private let handler: @Sendable (HTTPRequest) async -> HTTPResponse
    private let onClose: @Sendable (HTTPConnection) -> Void
    private var parser = HTTPRequestParser()
    private var busy = false
    private var closed = false

    init(connection: NWConnection, queue: DispatchQueue,
         handler: @escaping @Sendable (HTTPRequest) async -> HTTPResponse,
         onClose: @escaping @Sendable (HTTPConnection) -> Void) {
        self.connection = connection; self.queue = queue; self.handler = handler; self.onClose = onClose
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled: self?.close()
            default: break
            }
        }
        connection.start(queue: queue)
        receive()
    }

    func close() {
        queue.async { [self] in
            guard !closed else { return }
            closed = true
            connection.cancel()
            onClose(self)
        }
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !data.isEmpty { self.parser.append(data) }
            self.processBuffered()
            if isComplete || error != nil {
                if !self.busy { self.close() }
                return
            }
            if !self.busy { self.receive() }
        }
    }

    /// Answers the next complete request in the buffer, one at a time, in order.
    private func processBuffered() {
        guard !busy, !closed else { return }
        let request: HTTPRequest?
        do {
            request = try parser.next()
        } catch let e as HTTPParseError {
            let status = switch e {
            case .lengthRequired: 411
            case .tooLarge: 413
            case .unsupportedTransferEncoding: 501
            case .malformed: 400
            }
            send(HTTPResponse(status: status), keepAlive: false)
            return
        } catch {
            send(HTTPResponse(status: 400), keepAlive: false)
            return
        }
        guard let request else { return }
        busy = true
        let handler = self.handler
        Task { [weak self] in
            let response = await handler(request)
            guard let self else { return }
            self.queue.async {
                self.send(response, keepAlive: request.keepAlive)
            }
        }
    }

    private func send(_ response: HTTPResponse, keepAlive: Bool) {
        connection.send(content: response.serialized(keepAlive: keepAlive), completion: .contentProcessed { [weak self] _ in
            guard let self else { return }
            self.busy = false
            if !keepAlive { self.close(); return }
            self.processBuffered()
            if !self.busy { self.receive() }
        })
    }
}

final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    /// Returns true the first time only.
    func setOnce() -> Bool { lock.withLock { if value { return false }; value = true; return true } }
}
