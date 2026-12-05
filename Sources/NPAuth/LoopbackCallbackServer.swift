import Foundation
import Network

/// A one-shot HTTP server on 127.0.0.1 that catches an OAuth redirect such as
/// `http://127.0.0.1:8765/callback?code=…&state=…`.
///
/// It answers the browser with a short "you can go back to NotchPress" page, hands the full
/// callback URL to `waitForCallback()`, and stops. Requests for other paths (a favicon, say)
/// get a 404 and the server keeps waiting.
///
/// ```swift
/// let server = LoopbackCallbackServer(port: 8765)
/// let port = try await server.start()
/// NSWorkspace.shared.open(oauth.authorizationURL(state: state))
/// let callback = try await server.waitForCallback()
/// let code = try oauth.parseCallback(callback, expectedState: state)
/// ```
public final class LoopbackCallbackServer: @unchecked Sendable {
    public let path: String
    public let timeout: Duration
    private let requestedPort: UInt16

    private let queue = DispatchQueue(label: "com.derekhanson.notchpress.loopback")
    private let lock = NSLock()
    // Guarded by `lock`.
    private var listener: NWListener?
    private var boundPort: UInt16?
    private var startContinuation: CheckedContinuation<UInt16, Error>?
    private var waiter: CheckedContinuation<URL, Error>?
    private var outcome: Result<URL, Error>?

    /// - Parameters:
    ///   - port: The port to listen on. 0 picks a free one (fine for tests; WordPress.com needs the registered port).
    ///   - path: The callback path to accept, such as `/callback`.
    ///   - timeout: How long `waitForCallback()` waits before giving up.
    public init(port: UInt16 = 0, path: String = "/callback", timeout: Duration = .seconds(300)) {
        self.requestedPort = port
        self.path = path.hasPrefix("/") ? path : "/" + path
        self.timeout = timeout
    }

    deinit { listener?.cancel() }

    /// The port being listened on, once started.
    public var port: UInt16? { lock.withLock { boundPort } }

    /// `http://127.0.0.1:<port><path>`, once started.
    public var redirectURI: URL? {
        port.flatMap { URL(string: "http://127.0.0.1:\($0)\(path)") }
    }

    /// Starts listening on 127.0.0.1 only and returns the bound port.
    @discardableResult
    public func start() async throws -> UInt16 {
        if let p = port { return p }
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.acceptLocalOnly = true
        let nwPort = NWEndpoint.Port(rawValue: requestedPort) ?? .any
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: nwPort)
        let listener: NWListener
        do {
            listener = try NWListener(using: parameters)
        } catch {
            throw AuthError.cantReach(host: "127.0.0.1:\(requestedPort)")
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection)
        }
        return try await withCheckedThrowingContinuation { continuation in
            lock.withLock {
                self.listener = listener
                self.startContinuation = continuation
            }
            listener.stateUpdateHandler = { [weak self] state in
                self?.listenerStateChanged(state)
            }
            listener.start(queue: queue)
        }
    }

    /// Waits for the browser to hit the callback path and returns the full callback URL.
    /// Throws `AuthError.timedOut` after `timeout`, or `AuthError.cancelled` after `cancel()`.
    public func waitForCallback() async throws -> URL {
        let timeout = self.timeout
        let timer = Task { [weak self] in
            try await Task.sleep(for: timeout)
            self?.finish(.failure(AuthError.timedOut))
        }
        defer { timer.cancel() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
                let ready: Result<URL, Error>? = lock.withLock {
                    if let outcome { return outcome }
                    waiter = continuation
                    return nil
                }
                if let ready { continuation.resume(with: ready) }
            }
        } onCancel: {
            self.cancel()
        }
    }

    /// Stops listening. A pending `waitForCallback()` throws `AuthError.cancelled`.
    public func cancel() {
        finish(.failure(AuthError.cancelled))
    }

    // MARK: Private

    private func listenerStateChanged(_ state: NWListener.State) {
        switch state {
        case .ready:
            let (continuation, port): (CheckedContinuation<UInt16, Error>?, UInt16) = lock.withLock {
                let p = listener?.port?.rawValue ?? requestedPort
                boundPort = p
                defer { startContinuation = nil }
                return (startContinuation, p)
            }
            continuation?.resume(returning: port)
        case .failed:
            let continuation = lock.withLock {
                defer { startContinuation = nil }
                return startContinuation
            }
            continuation?.resume(throwing: AuthError.cantReach(host: "127.0.0.1:\(requestedPort)"))
            finish(.failure(AuthError.cantReach(host: "127.0.0.1:\(requestedPort)")))
        case .cancelled:
            let continuation = lock.withLock {
                defer { startContinuation = nil }
                return startContinuation
            }
            continuation?.resume(throwing: AuthError.cancelled)
        default:
            break
        }
    }

    private func finish(_ result: Result<URL, Error>) {
        let (continuation, listener): (CheckedContinuation<URL, Error>?, NWListener?) = lock.withLock {
            guard outcome == nil else { return (nil, nil) }
            outcome = result
            defer { waiter = nil; self.listener = nil }
            return (waiter, self.listener)
        }
        listener?.cancel()
        continuation?.resume(with: result)
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(on: connection, buffer: Data())
    }

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, isComplete, error in
            guard let self else { connection.cancel(); return }
            var buffer = buffer
            if let data { buffer.append(data) }
            if buffer.range(of: Data("\r\n\r\n".utf8)) != nil {
                self.respond(to: buffer, on: connection)
            } else if error != nil || isComplete || buffer.count > 16_384 {
                connection.cancel()
            } else {
                self.receive(on: connection, buffer: buffer)
            }
        }
    }

    private func respond(to request: Data, on connection: NWConnection) {
        let head = String(decoding: request, as: UTF8.self)
        let parts = (head.components(separatedBy: "\r\n").first ?? "").split(separator: " ")
        let port = self.port ?? requestedPort
        guard parts.count >= 2, parts[0] == "GET",
              let callback = URL(string: "http://127.0.0.1:\(port)\(parts[1])"),
              callback.path() == path || (callback.path().isEmpty && path == "/")
        else {
            send(status: "404 Not Found", body: "Not found", contentType: "text/plain", on: connection, then: nil)
            return
        }
        send(status: "200 OK", body: Self.page, contentType: "text/html; charset=utf-8", on: connection) { [weak self] in
            self?.finish(.success(callback))
        }
    }

    private func send(status: String, body: String, contentType: String, on connection: NWConnection,
                      then completion: (@Sendable () -> Void)?) {
        let bodyData = Data(body.utf8)
        let header = "HTTP/1.1 \(status)\r\nContent-Type: \(contentType)\r\nContent-Length: \(bodyData.count)\r\n"
            + "Cache-Control: no-store\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(header.utf8) + bodyData, completion: .contentProcessed { _ in
            connection.cancel()
            completion?()
        })
    }

    static let page = """
    <!doctype html>
    <html lang="en"><head><meta charset="utf-8"><title>NotchPress</title>
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <style>
    body{font:16px/1.5 -apple-system,BlinkMacSystemFont,sans-serif;display:grid;place-items:center;min-height:90vh;margin:0;color:#1d1d1f;background:#f5f5f7}
    @media (prefers-color-scheme: dark){body{color:#f5f5f7;background:#1d1d1f}}
    main{text-align:center;max-width:28em;padding:2em}
    h1{font-size:1.4em;margin:0 0 .4em}
    </style></head>
    <body><main><h1>You can go back to NotchPress</h1><p>NotchPress will take it from here. It's safe to close this tab.</p></main></body></html>
    """
}
