import Foundation
import Testing
@testable import NPAI
import NPCore

@Suite struct HTTPParserTests {
    @Test func parsesSplitBodyAndPipelining() throws {
        var p = HTTPRequestParser()
        p.append(Data("POST /mcp HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: 10\r\nX-A: 1\r\n".utf8))
        #expect(try p.next() == nil)
        p.append(Data("\r\n01234".utf8))
        #expect(try p.next() == nil)
        p.append(Data("56789GET /mcp HTTP/1.1\r\nConnection: close\r\n\r\n".utf8))
        let first = try #require(try p.next())
        #expect(first.method == "POST")
        #expect(first.body == Data("0123456789".utf8))
        #expect(first.headers["x-a"] == "1")
        #expect(first.keepAlive)
        let second = try #require(try p.next())
        #expect(second.method == "GET")
        #expect(!second.keepAlive)
        #expect(try p.next() == nil)
    }

    @Test func errors() {
        var noLength = HTTPRequestParser()
        noLength.append(Data("POST /mcp HTTP/1.1\r\nHost: x\r\n\r\n".utf8))
        #expect(throws: HTTPParseError.lengthRequired) { try noLength.next() }

        var chunked = HTTPRequestParser()
        chunked.append(Data("POST /mcp HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n".utf8))
        #expect(throws: HTTPParseError.unsupportedTransferEncoding) { try chunked.next() }

        var garbage = HTTPRequestParser()
        garbage.append(Data("hello\r\n\r\n".utf8))
        #expect(throws: HTTPParseError.malformed) { try garbage.next() }

        var huge = HTTPRequestParser()
        huge.append(Data("POST /mcp HTTP/1.1\r\nContent-Length: 999999999\r\n\r\n".utf8))
        #expect(throws: HTTPParseError.tooLarge) { try huge.next() }
    }

    @Test func originAndHostChecks() {
        #expect(MCPHTTPListener.isLocalOrigin("http://localhost:3000"))
        #expect(MCPHTTPListener.isLocalOrigin("http://127.0.0.1"))
        #expect(MCPHTTPListener.isLocalOrigin("https://[::1]:8080"))
        #expect(!MCPHTTPListener.isLocalOrigin("https://evil.example"))
        #expect(!MCPHTTPListener.isLocalOrigin("http://localhost.evil.example"))
        #expect(!MCPHTTPListener.isLocalOrigin("null"))
        #expect(MCPHTTPListener.isLocalHost("127.0.0.1:5555"))
        #expect(MCPHTTPListener.isLocalHost("[::1]:5555"))
        #expect(!MCPHTTPListener.isLocalHost("attacker.example:5555"))
        #expect(MCPHTTPListener.authorized("Bearer abc", token: "abc"))
        #expect(MCPHTTPListener.authorized("bearer abc", token: "abc"))
        #expect(!MCPHTTPListener.authorized("Bearer abd", token: "abc"))
        #expect(!MCPHTTPListener.authorized("Basic abc", token: "abc"))
        #expect(!MCPHTTPListener.authorized(nil, token: "abc"))
    }

    @Test func headerValueEncoding() {
        #expect(MCPServer.encodeHeaderValue("list_sites") == "list_sites")
        let encoded = MCPServer.encodeHeaderValue("Hello, 世界")
        #expect(encoded == "=?base64?SGVsbG8sIOS4lueVjA==?=")
        #expect(MCPServer.decodeHeaderValue(encoded) == "Hello, 世界")
    }
}

/// Starts a real listener on 127.0.0.1 for each test.
struct LiveListener {
    let listener: MCPHTTPListener
    let port: UInt16
    let host: FakeHost
    let session: URLSession

    static func start() async throws -> LiveListener {
        let host = FakeHost(sites: [Fixtures.site()])
        let token = MCPEndpoint.makeToken()
        let listener = MCPHTTPListener(server: MCPServer(host: host, version: "1"), token: token)
        let port = try await listener.start()
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [:]
        return LiveListener(listener: listener, port: port, token: token, host: host, session: URLSession(configuration: config))
    }

    private init(listener: MCPHTTPListener, port: UInt16, token: String, host: FakeHost, session: URLSession) {
        self.listener = listener; self.port = port; self.host = host; self.session = session
        self.tokenOverride = token
    }
    private let tokenOverride: String
    var bearer: String { tokenOverride }

    func request(_ method: String = "POST", path: String = "/mcp", body: String? = nil, headers: [String: String] = [:], auth: String?? = .none) async throws -> (Int, Data) {
        var req = URLRequest(url: URL(string: "http://127.0.0.1:\(port)\(path)")!)
        req.httpMethod = method
        if let body { req.httpBody = Data(body.utf8); req.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        switch auth {
        case .none: req.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        case .some(let value?): req.setValue(value, forHTTPHeaderField: "Authorization")
        case .some(nil): break
        }
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        let (data, response) = try await session.data(for: req)
        return ((response as! HTTPURLResponse).statusCode, data)
    }
}

@Suite(.serialized) struct HTTPListenerTests {
    @Test func fullFlowOverLoopback() async throws {
        let live = try await LiveListener.start()
        defer { live.listener.stop() }
        #expect(live.port > 0)
        #expect(live.listener.port == live.port)

        let (s1, d1) = try await live.request(body: #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{}}}"#)
        #expect(s1 == 200)
        #expect(JSONValue.decode(d1)?["result"]?["protocolVersion"] == "2025-11-25")

        let (s2, d2) = try await live.request(body: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#)
        #expect(s2 == 202)
        #expect(d2.isEmpty)

        let (s3, d3) = try await live.request(body: #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"create_draft","arguments":{"title":"Over HTTP"}}}"#)
        #expect(s3 == 200)
        #expect(JSONValue.decode(d3)?["result"]?["structuredContent"]?["title"] == "Over HTTP")
        #expect(try await live.host.listDrafts().count == 1)

        // Modern request with mirrored headers.
        let modern = #"{"jsonrpc":"2.0","id":3,"method":"tools/list","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{}}}}"#
        let (s4, d4) = try await live.request(body: modern, headers: ["MCP-Protocol-Version": "2026-07-28", "Mcp-Method": "tools/list"])
        #expect(s4 == 200)
        #expect(JSONValue.decode(d4)?["result"]?["resultType"] == "complete")
        let (s5, _) = try await live.request(body: modern, headers: ["MCP-Protocol-Version": "2026-07-28"])
        #expect(s5 == 400)
    }

    @Test func authAndOriginRules() async throws {
        let live = try await LiveListener.start()
        defer { live.listener.stop() }
        let ping = #"{"jsonrpc":"2.0","id":1,"method":"ping"}"#
        #expect(try await live.request(body: ping, auth: .some(nil)).0 == 401)
        #expect(try await live.request(body: ping, auth: .some("Bearer wrong")).0 == 401)
        #expect(try await live.request(body: ping, headers: ["Origin": "https://evil.example"]).0 == 403)
        #expect(try await live.request(body: ping, headers: ["Origin": "http://localhost:6274"]).0 == 200)
        #expect(try await live.request("GET").0 == 405)
        #expect(try await live.request("DELETE").0 == 405)
        #expect(try await live.request(path: "/other", body: ping).0 == 404)
        #expect(try await live.request(body: ping, headers: ["Content-Type": "text/plain"]).0 == 415)
    }

    @Test func splitBodyAndKeepAliveOverRawSocket() async throws {
        let live = try await LiveListener.start()
        defer { live.listener.stop() }
        let body1 = #"{"jsonrpc":"2.0","id":1,"method":"ping"}"#
        let body2 = #"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#
        let head1 = "POST /mcp HTTP/1.1\r\nHost: 127.0.0.1:\(live.port)\r\nAuthorization: Bearer \(live.bearer)\r\nContent-Type: application/json\r\nContent-Length: \(body1.utf8.count)\r\n\r\n"
        let head2 = "POST /mcp HTTP/1.1\r\nHost: 127.0.0.1:\(live.port)\r\nAuthorization: Bearer \(live.bearer)\r\nContent-Type: application/json\r\nContent-Length: \(body2.utf8.count)\r\nConnection: close\r\n\r\n"

        let socket = try RawSocket(port: live.port)
        defer { socket.close() }
        let split = body1.index(body1.startIndex, offsetBy: 10)
        try socket.write(head1 + body1[..<split])
        try await Task.sleep(for: .milliseconds(150))
        try socket.write(String(body1[split...]))
        // Second request on the same connection, also split mid-header.
        try await Task.sleep(for: .milliseconds(50))
        try socket.write(String(head2.prefix(20)))
        try await Task.sleep(for: .milliseconds(100))
        try socket.write(String(head2.dropFirst(20)) + body2)
        let all = String(decoding: socket.readAll(), as: UTF8.self)
        let responses = all.components(separatedBy: "HTTP/1.1 200 OK").count - 1
        #expect(responses == 2, "\(all)")
        #expect(all.contains(#""id":1"#))
        #expect(all.contains(#""tools":["#))
        #expect(all.contains("Connection: close"))
    }
}

/// A blocking BSD socket client so tests control exactly how bytes are split.
final class RawSocket: @unchecked Sendable {
    let fd: Int32
    init(port: UInt16) throws {
        fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let r = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        if r != 0 { throw POSIXError(.ECONNREFUSED) }
        var tv = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
    }
    func write(_ s: some StringProtocol) throws {
        let bytes = Array(s.utf8)
        let n = bytes.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
        if n != bytes.count { throw POSIXError(.EIO) }
    }
    /// Reads until the server closes the connection (or the 5 second timeout).
    func readAll() -> Data {
        var out = Data()
        var buf = [UInt8](repeating: 0, count: 4096)
        while true {
            let n = Darwin.read(fd, &buf, buf.count)
            if n <= 0 { break }
            out.append(buf, count: n)
        }
        return out
    }
    func close() { Darwin.close(fd) }
}

@Suite struct EndpointFileTests {
    @Test func writeReadPermissions() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "np-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = MCPEndpointFile(url: dir.appending(path: "mcp-endpoint.json"))
        #expect(file.read() == nil)
        let endpoint = MCPEndpoint(port: 4242, token: MCPEndpoint.makeToken())
        try file.write(endpoint)
        #expect(file.read() == endpoint)
        let attrs = try FileManager.default.attributesOfItem(atPath: file.url.path)
        #expect((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600)
        try file.write(MCPEndpoint(port: 1, token: "t"))
        #expect(file.read()?.port == 1)
        file.remove()
        #expect(file.read() == nil)
        #expect(endpoint.token.count == 64)
        #expect(MCPEndpoint.makeToken() != endpoint.token)
    }

    @Test func defaultLocation() {
        #expect(MCPEndpointFile.defaultURL.path.hasSuffix("Library/Application Support/NotchPress/mcp-endpoint.json"))
    }
}

@Suite(.serialized) struct StdioBridgeTests {
    func tempEndpointFile() -> MCPEndpointFile {
        MCPEndpointFile(url: FileManager.default.temporaryDirectory.appending(path: "np-\(UUID().uuidString)/mcp-endpoint.json"))
    }

    @Test func offlineAnswersWhatItCan() async throws {
        let bridge = MCPStdioBridge(endpointFile: tempEndpointFile(), version: "9.9")
        let initReply = try #require(await bridge.process(line: #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{}}}"#))
        #expect(JSONValue.parse(initReply)["result"]?["serverInfo"]?["version"] == "9.9")
        #expect(await bridge.process(line: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)
        let list = try #require(await bridge.process(line: #"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#))
        #expect(JSONValue.parse(list)["result"]?["tools"]?.arrayValue?.count == 8)
        let call = try #require(await bridge.process(line: #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"list_sites","arguments":{}}}"#))
        let result = JSONValue.parse(call)["result"]
        #expect(result?.isError == true)
        #expect(result?.text.contains("Open NotchPress first") == true)
        #expect(await bridge.process(line: "   ") == nil)
        #expect(!call.contains("\n"))
    }

    @Test func staleEndpointFallsBackOffline() async throws {
        let file = tempEndpointFile()
        defer { file.remove() }
        // A port nothing listens on.
        try file.write(MCPEndpoint(port: 1, token: "t"))
        let bridge = MCPStdioBridge(endpointFile: file, version: "1")
        let reply = try #require(await bridge.process(line: #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"list_sites"}}"#))
        #expect(reply.contains("Open NotchPress first"))
    }

    @Test func forwardsToRunningApp() async throws {
        let live = try await LiveListener.start()
        defer { live.listener.stop() }
        let file = tempEndpointFile()
        defer { file.remove() }
        try file.write(MCPEndpoint(port: live.port, token: live.bearer))
        let bridge = MCPStdioBridge(endpointFile: file, version: "1")

        let created = try #require(await bridge.process(line: #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"create_draft","arguments":{"title":"Bridged"}}}"#))
        #expect(JSONValue.parse(created)["result"]?["structuredContent"]?["title"] == "Bridged")
        #expect(try await live.host.listDrafts().first?.title == "Bridged")
        #expect(await bridge.process(line: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)

        // Modern messages get their headers mirrored so the app's checks pass.
        let modern = try #require(await bridge.process(line: #"{"jsonrpc":"2.0","id":"x","method":"tools/call","params":{"name":"list_sites","arguments":{},"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{}}}}"#))
        #expect(JSONValue.parse(modern)["result"]?["resultType"] == "complete")

        // A wrong token surfaces as an error, not a hang.
        try file.write(MCPEndpoint(port: live.port, token: "wrong"))
        let rejected = try #require(await bridge.process(line: #"{"jsonrpc":"2.0","id":5,"method":"ping"}"#))
        #expect(rejected.contains("rejected the connection"))
    }

    @Test func mirroredHeaders() {
        let h = MCPStdioBridge.mirroredHeaders(for: .parse(#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"get_draft","_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28"}}}"#))
        #expect(h == ["MCP-Protocol-Version": "2026-07-28", "Mcp-Method": "tools/call", "Mcp-Name": "get_draft"])
        #expect(MCPStdioBridge.mirroredHeaders(for: .parse(#"{"jsonrpc":"2.0","id":1,"method":"ping"}"#)).isEmpty)
    }
}
