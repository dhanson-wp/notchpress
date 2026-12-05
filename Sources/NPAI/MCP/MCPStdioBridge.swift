import Foundation
import NPCore

/// Connects stdio MCP clients (Claude Desktop, Cursor, and others that launch `NotchPress --mcp`) to the
/// running app. Each newline-delimited JSON-RPC message from stdin is forwarded to the app's HTTP listener,
/// found through the endpoint file, and the reply is written to stdout. When the app isn't running, the bridge
/// still answers `initialize`, `server/discover`, `ping`, and `tools/list`, and tool calls get a clear
/// "Open NotchPress first" tool error. Logs go to stderr only.
public final class MCPStdioBridge: Sendable {
    let endpointFile: MCPEndpointFile
    let session: URLSession
    let offline: MCPServer

    public init(endpointFile: MCPEndpointFile = MCPEndpointFile(), version: String, session: URLSession? = nil) {
        self.endpointFile = endpointFile
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 600 // publish_draft can wait for a click in the notch
            config.timeoutIntervalForResource = 900
            config.connectionProxyDictionary = [:]
            self.session = URLSession(configuration: config)
        }
        self.offline = MCPServer(host: OfflineToolHost(), version: version)
    }

    /// Runs the bridge until stdin closes, then exits the process.
    public static func run(version: String, endpointFile: MCPEndpointFile = MCPEndpointFile()) async -> Never {
        let bridge = MCPStdioBridge(endpointFile: endpointFile, version: version)
        log("NotchPress MCP bridge started.")
        do {
            for try await line in FileHandle.standardInput.bytes.lines {
                if let reply = await bridge.process(line: line) { writeLine(reply) }
            }
        } catch {
            log("Stopped reading stdin: \(error.localizedDescription)")
        }
        exit(0)
    }

    /// Handles one line from stdin. Returns the line to write to stdout, or nil.
    public func process(line: String) async -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let data = Data(trimmed.utf8)
        let message = JSONValue.decode(data)

        if let reply = await forward(data, message: message) {
            return reply.isEmpty ? nil : String(decoding: reply, as: UTF8.self)
        }
        // The app isn't reachable: answer what we can on our own.
        return await offline.handle(data).map { String(decoding: $0, as: UTF8.self) }
    }

    /// Sends a message to the running app. Returns nil when the app can't be reached,
    /// or the reply body (empty for 202 Accepted).
    func forward(_ data: Data, message: JSONValue?) async -> Data? {
        guard let endpoint = endpointFile.read() else { return nil }
        switch await post(data, message: message, endpoint: endpoint) {
        case .reply(let body): return body
        case .unreachable: return nil
        case .unauthorized:
            // The app may have restarted with a new token since we read the file.
            guard let fresh = endpointFile.read(), fresh != endpoint else { return authFailure(message) }
            if case .reply(let body) = await post(data, message: message, endpoint: fresh) { return body }
            return authFailure(message)
        }
    }

    enum PostResult { case reply(Data), unreachable, unauthorized }

    private func post(_ data: Data, message: JSONValue?, endpoint: MCPEndpoint) async -> PostResult {
        var req = URLRequest(url: endpoint.url)
        req.httpMethod = "POST"
        req.httpBody = data
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        req.setValue("Bearer \(endpoint.token)", forHTTPHeaderField: "Authorization")
        for (k, v) in Self.mirroredHeaders(for: message) { req.setValue(v, forHTTPHeaderField: k) }
        do {
            let (body, response) = try await session.data(for: req)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 401 { return .unauthorized }
            if status == 202 || body.isEmpty { return .reply(Data()) }
            if JSONValue.decode(body) != nil { return .reply(body) }
            Self.log("Unexpected reply from NotchPress (HTTP \(status)).")
            return .reply(errorReply(for: message, "NotchPress sent an unexpected reply (HTTP \(status)).") ?? Data())
        } catch {
            return .unreachable
        }
    }

    /// The Streamable HTTP headers that mirror body fields, so the app's checks pass.
    static func mirroredHeaders(for message: JSONValue?) -> [String: String] {
        guard let message, let method = message["method"]?.stringValue else { return [:] }
        var h: [String: String] = [:]
        if let version = message["params"]?["_meta"]?[MCPServer.metaVersion]?.stringValue {
            h["MCP-Protocol-Version"] = version
            h["Mcp-Method"] = method
            if let name = message["params"]?["name"]?.stringValue ?? message["params"]?["uri"]?.stringValue {
                h["Mcp-Name"] = MCPServer.encodeHeaderValue(name)
            }
        }
        return h
    }

    private func authFailure(_ message: JSONValue?) -> Data {
        Self.log("NotchPress rejected the bridge's token.")
        return errorReply(for: message, "NotchPress rejected the connection. Quit and reopen NotchPress, then try again.") ?? Data()
    }

    private func errorReply(for message: JSONValue?, _ text: String) -> Data? {
        guard let id = message?["id"], id != .null else { return nil }
        return RPC.error(id: id, code: RPCCode.internalError, message: text).encoded()
    }

    static func writeLine(_ line: String) {
        // Messages must not contain embedded newlines; compact JSON never does.
        FileHandle.standardOutput.write(Data((line.replacingOccurrences(of: "\n", with: " ") + "\n").utf8))
    }

    static func log(_ message: String) {
        FileHandle.standardError.write(Data("[notchpress-mcp] \(message)\n".utf8))
    }
}
