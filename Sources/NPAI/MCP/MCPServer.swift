import Foundation
import NPCore

/// What the HTTP transport should send back for one POST.
public struct MCPHTTPReply: Sendable, Equatable {
    public var status: Int
    /// A JSON body, or nil for `202 Accepted` with no body.
    public var body: Data?
}

/// NotchPress's Model Context Protocol server. Transport-agnostic: hand it JSON-RPC bytes, get bytes back.
///
/// It speaks both eras of MCP:
/// - Modern (2026-07-28): every request carries its version and client capabilities in `_meta`;
///   there is no handshake, and `server/discover` describes the server.
/// - Legacy (2024-11-05 through 2025-11-25): `initialize` negotiates a version, then `tools/*` calls follow.
///   Requests that arrive without an `initialize` (for example after NotchPress restarts) are still served.
public actor MCPServer {
    public static let modernVersions = ["2026-07-28"]
    public static let legacyVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
    public static var supportedVersions: [String] { modernVersions + legacyVersions }

    static let metaVersion = "io.modelcontextprotocol/protocolVersion"
    static let metaCapabilities = "io.modelcontextprotocol/clientCapabilities"
    static let metaServerInfo = "io.modelcontextprotocol/serverInfo"

    public let serverName: String
    public let version: String
    public let instructions: String
    private let runner: MCPToolRunner
    /// The version agreed in the most recent `initialize`, for legacy clients.
    private(set) var legacyVersion: String?

    public init(host: MCPToolHost, serverName: String = "NotchPress", version: String, instructions: String? = nil) {
        self.serverName = serverName
        self.version = version
        self.runner = MCPToolRunner(host: host)
        self.instructions = instructions ?? """
        NotchPress drafts and publishes posts to the person's WordPress sites. Call list_sites first to see \
        their sites and what each supports. create_draft and update_draft only save drafts, which appear in \
        the NotchPress notch. publish_draft usually waits for the person to click Publish in the notch; that's \
        expected, so don't retry it. Write post bodies in light Markdown, not HTML.
        """
    }

    // MARK: - Entry points

    /// Handles one message or batch. Returns nil when nothing should be sent back (notifications, client responses).
    public func handle(_ message: Data) async -> Data? {
        guard let value = JSONValue.decode(message) else {
            return RPC.error(id: nil, code: RPCCode.parseError, message: "Parse error: the message isn't valid JSON.").encoded()
        }
        return await handle(value, versionHint: nil)?.encoded()
    }

    /// Handles one Streamable HTTP POST body. `headers` keys may be any case.
    public func handleHTTP(body: Data, headers: [String: String]) async -> MCPHTTPReply {
        var h: [String: String] = [:]
        for (k, v) in headers { h[k.lowercased()] = v }
        guard let value = JSONValue.decode(body) else {
            let err = RPC.error(id: nil, code: RPCCode.parseError, message: "Parse error: the body isn't valid JSON.")
            return MCPHTTPReply(status: 400, body: err.encoded())
        }
        let headerVersion = h["mcp-protocol-version"]
        if let headerVersion, !Self.supportedVersions.contains(headerVersion) {
            return MCPHTTPReply(status: 400, body: unsupportedVersion(id: value["id"], requested: headerVersion).encoded())
        }
        let message = value.objectValue
        let metaVersion = message?["params"]?["_meta"]?[Self.metaVersion]?.stringValue
        let isModern = metaVersion.map(Self.modernVersions.contains) == true
            || (headerVersion.map(Self.modernVersions.contains) == true)

        if isModern, let message, message["method"] != nil {
            if let problem = Self.headerMismatch(message: message, headers: h) {
                let err = RPC.error(id: message["id"], code: RPCCode.headerMismatch, message: "Header mismatch: \(problem)")
                return MCPHTTPReply(status: 400, body: err.encoded())
            }
        }

        guard let reply = await handle(value, versionHint: headerVersion) else { return MCPHTTPReply(status: 202, body: nil) }
        var status = 200
        if isModern, let code = reply["error"]?["code"]?.intValue {
            switch code {
            case RPCCode.methodNotFound: status = 404
            case RPCCode.parseError, RPCCode.invalidRequest, RPCCode.invalidParams, RPCCode.headerMismatch,
                 RPCCode.missingClientCapability, RPCCode.unsupportedProtocolVersion: status = 400
            default: status = 200
            }
        } else if reply["error"]?["code"]?.intValue == RPCCode.unsupportedProtocolVersion {
            status = 400
        }
        return MCPHTTPReply(status: status, body: reply.encoded())
    }

    // MARK: - Dispatch

    private func handle(_ value: JSONValue, versionHint: String?) async -> JSONValue? {
        if let batch = value.arrayValue {
            guard !batch.isEmpty else {
                return RPC.error(id: nil, code: RPCCode.invalidRequest, message: "Invalid request: empty batch.")
            }
            // JSON-RPC batches exist only in protocol version 2025-03-26.
            guard (versionHint ?? legacyVersion) == "2025-03-26" else {
                return RPC.error(id: nil, code: RPCCode.invalidRequest,
                                 message: "Invalid request: batches aren't supported in this protocol version. Send one message at a time.")
            }
            var replies: [JSONValue] = []
            for item in batch { if let r = await process(item, versionHint: versionHint) { replies.append(r) } }
            return replies.isEmpty ? nil : .array(replies)
        }
        return await process(value, versionHint: versionHint)
    }

    private func process(_ value: JSONValue, versionHint: String?) async -> JSONValue? {
        guard let msg = value.objectValue else {
            return RPC.error(id: nil, code: RPCCode.invalidRequest, message: "Invalid request: expected a JSON-RPC object.")
        }
        let id = msg["id"]
        guard msg["jsonrpc"]?.stringValue == "2.0" else {
            return RPC.error(id: id, code: RPCCode.invalidRequest, message: "Invalid request: jsonrpc must be \"2.0\".")
        }
        guard let method = msg["method"]?.stringValue else {
            // A response from the client. NotchPress never sends requests, so there's nothing to match it to.
            if msg["result"] != nil || msg["error"] != nil { return nil }
            return RPC.error(id: id, code: RPCCode.invalidRequest, message: "Invalid request: method is missing.")
        }
        guard let id else { return nil } // A notification, such as notifications/initialized. Nothing to answer.
        switch id {
        case .string, .number: break
        default:
            return RPC.error(id: nil, code: RPCCode.invalidRequest, message: "Invalid request: id must be a string or a number.")
        }
        let params = msg["params"]
        if let params, params.objectValue == nil {
            return RPC.error(id: id, code: RPCCode.invalidParams, message: "Invalid params: params must be an object.")
        }

        // Which era is this request from?
        let meta = params?["_meta"]
        if let requested = meta?[Self.metaVersion]?.stringValue, method != "initialize" {
            if Self.modernVersions.contains(requested) {
                guard meta?[Self.metaCapabilities]?.objectValue != nil else {
                    return RPC.error(id: id, code: RPCCode.invalidParams,
                                     message: "Invalid params: _meta is missing \(Self.metaCapabilities).")
                }
                return await modern(method: method, id: id, params: params, version: requested)
            }
            if !Self.legacyVersions.contains(requested) { return unsupportedVersion(id: id, requested: requested) }
            return await legacy(method: method, id: id, params: params, version: requested)
        }
        var version = legacyVersion ?? Self.legacyVersions[0]
        if let versionHint, Self.legacyVersions.contains(versionHint) { version = versionHint }
        return await legacy(method: method, id: id, params: params, version: version)
    }

    private func modern(method: String, id: JSONValue, params: JSONValue?, version: String) async -> JSONValue {
        let result: JSONValue
        switch method {
        case "server/discover":
            result = obj([
                "supportedVersions": strs(Self.supportedVersions),
                "capabilities": obj(["tools": obj(["listChanged": false])]),
                "instructions": .string(instructions),
            ])
        case "ping":
            result = obj([:])
        case "tools/list":
            result = MCPTools.listJSON(version: version)
        case "tools/call":
            switch await callTool(params: params, version: version) {
            case .success(let r): result = r
            case .failure(let e): return RPC.error(id: id, code: e.code, message: e.message)
            }
        default:
            return RPC.error(id: id, code: RPCCode.methodNotFound, message: "Method not found: \(method)")
        }
        guard case .object(var o) = result else { return RPC.result(id: id, result) }
        o["resultType"] = "complete"
        var meta = o["_meta"]?.objectValue ?? [:]
        meta[Self.metaServerInfo] = obj(["name": .string(serverName), "version": .string(self.version)])
        o["_meta"] = .object(meta)
        return RPC.result(id: id, .object(o))
    }

    private func legacy(method: String, id: JSONValue, params: JSONValue?, version: String) async -> JSONValue {
        switch method {
        case "initialize":
            let requested = params?["protocolVersion"]?.stringValue ?? ""
            let chosen = Self.legacyVersions.contains(requested) ? requested : Self.legacyVersions[0]
            legacyVersion = chosen
            var serverInfo: [String: JSONValue] = ["name": .string(serverName), "version": .string(self.version)]
            if chosen >= "2025-06-18" { serverInfo["title"] = "NotchPress" }
            return RPC.result(id: id, obj([
                "protocolVersion": .string(chosen),
                "capabilities": obj(["tools": obj(["listChanged": false])]),
                "serverInfo": .object(serverInfo),
                "instructions": .string(instructions),
            ]))
        case "ping":
            return RPC.result(id: id, obj([:]))
        case "server/discover":
            return RPC.result(id: id, obj([
                "supportedVersions": strs(Self.supportedVersions),
                "capabilities": obj(["tools": obj(["listChanged": false])]),
                "instructions": .string(instructions),
                "_meta": obj([Self.metaServerInfo: obj(["name": .string(serverName), "version": .string(self.version)])]),
            ]))
        case "tools/list":
            return RPC.result(id: id, MCPTools.listJSON(version: version))
        case "tools/call":
            switch await callTool(params: params, version: version) {
            case .success(let r): return RPC.result(id: id, r)
            case .failure(let e): return RPC.error(id: id, code: e.code, message: e.message)
            }
        default:
            return RPC.error(id: id, code: RPCCode.methodNotFound, message: "Method not found: \(method)")
        }
    }

    struct ProtocolError: Error { let code: Int; let message: String }

    private func callTool(params: JSONValue?, version: String) async -> Result<JSONValue, ProtocolError> {
        guard let name = params?["name"]?.stringValue else {
            return .failure(ProtocolError(code: RPCCode.invalidParams, message: "Invalid params: tools/call needs a tool name."))
        }
        guard MCPTools.definition(named: name) != nil else {
            let names = MCPTools.definitions.map(\.name).joined(separator: ", ")
            return .failure(ProtocolError(code: RPCCode.invalidParams, message: "Unknown tool: \(name). Available tools: \(names)."))
        }
        let arguments = params?["arguments"] ?? .object([:])
        let outcome: ToolOutcome
        if arguments == .null {
            outcome = await runner.run(name, arguments: .object([:]))
        } else if arguments.objectValue == nil {
            outcome = .error("Invalid arguments for \(name): arguments must be an object.")
        } else {
            outcome = await runner.run(name, arguments: arguments)
        }
        let structuredAllowed = version >= "2025-06-18"
        return .success(obj([
            "content": arr([obj(["type": "text", "text": .string(outcome.text)])]),
            "structuredContent": structuredAllowed ? outcome.structured : nil,
            "isError": .bool(outcome.isError),
        ]))
    }

    private func unsupportedVersion(id: JSONValue?, requested: String) -> JSONValue {
        RPC.error(id: id, code: RPCCode.unsupportedProtocolVersion, message: "Unsupported protocol version",
                  data: obj(["supported": strs(Self.supportedVersions), "requested": .string(requested)]))
    }

    // MARK: - Streamable HTTP header checks (2026-07-28)

    /// Returns a description of the first header that's missing or doesn't match the body, or nil.
    static func headerMismatch(message: [String: JSONValue], headers h: [String: String]) -> String? {
        let method = message["method"]?.stringValue ?? ""
        let bodyVersion = message["params"]?["_meta"]?[metaVersion]?.stringValue
        guard let headerVersion = h["mcp-protocol-version"] else { return "MCP-Protocol-Version header is missing." }
        if let bodyVersion, bodyVersion != headerVersion {
            return "MCP-Protocol-Version header value '\(headerVersion)' does not match body value '\(bodyVersion)'"
        }
        guard message["id"] != nil else { return nil } // Header rules for notifications aren't defined.
        guard let headerMethod = h["mcp-method"] else { return "Mcp-Method header is missing." }
        if headerMethod != method { return "Mcp-Method header value '\(headerMethod)' does not match body value '\(method)'" }
        if ["tools/call", "resources/read", "prompts/get"].contains(method) {
            let params = message["params"]
            let bodyName = params?["name"]?.stringValue ?? params?["uri"]?.stringValue
            guard let raw = h["mcp-name"] else { return "Mcp-Name header is missing." }
            guard let decoded = decodeHeaderValue(raw) else { return "Mcp-Name header value is malformed." }
            if decoded != bodyName { return "Mcp-Name header value '\(decoded)' does not match body value '\(bodyName ?? "")'" }
        }
        return nil
    }

    /// Decodes the `=?base64?…?=` sentinel form used for non-ASCII header values.
    static func decodeHeaderValue(_ raw: String) -> String? {
        guard raw.hasPrefix("=?base64?"), raw.hasSuffix("?="), raw.count >= 11 else { return raw }
        let inner = String(raw.dropFirst(9).dropLast(2))
        guard let data = Data(base64Encoded: inner) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Encodes a header value, using the base64 sentinel when it isn't plain visible ASCII.
    static func encodeHeaderValue(_ value: String) -> String {
        let plain = value.unicodeScalars.allSatisfy { $0.value >= 0x20 && $0.value <= 0x7E }
            && value.first != " " && value.last != " "
            && !(value.hasPrefix("=?base64?") && value.hasSuffix("?="))
        return plain ? value : "=?base64?\(Data(value.utf8).base64EncodedString())?="
    }
}
