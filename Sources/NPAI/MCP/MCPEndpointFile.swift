import Foundation

/// Where the running app's MCP listener can be reached.
public struct MCPEndpoint: Codable, Sendable, Hashable {
    public var port: UInt16
    public var token: String
    public init(port: UInt16, token: String) { self.port = port; self.token = token }

    public var url: URL { URL(string: "http://127.0.0.1:\(port)/mcp")! }

    /// A new random bearer token (256 bits, hex).
    public static func makeToken() -> String {
        var rng = SystemRandomNumberGenerator() // arc4random on Darwin: cryptographically secure.
        return (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255, using: &rng)) }.joined()
    }
}

/// Reads and writes `mcp-endpoint.json`, readable only by this user (0600), so the stdio bridge can find the app.
public struct MCPEndpointFile: Sendable {
    public let url: URL

    public init(url: URL = MCPEndpointFile.defaultURL) { self.url = url }

    /// `~/Library/Application Support/NotchPress/mcp-endpoint.json`
    public static var defaultURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appending(path: "Library/Application Support")
        return support.appending(path: "NotchPress", directoryHint: .isDirectory).appending(path: "mcp-endpoint.json")
    }

    public func write(_ endpoint: MCPEndpoint) throws {
        let fm = FileManager.default
        let dir = url.deletingLastPathComponent()
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        let data = try enc.encode(endpoint)
        // Create the temporary file with 0600 from the start, so the token is never readable by others.
        let tmp = dir.appending(path: ".mcp-endpoint-\(UUID().uuidString).json")
        guard fm.createFile(atPath: tmp.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: tmp.path])
        }
        if rename(tmp.path, url.path) != 0 {
            let code = errno
            try? fm.removeItem(at: tmp)
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    /// The endpoint, or nil when the file doesn't exist or can't be read.
    public func read() -> MCPEndpoint? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(MCPEndpoint.self, from: data)
    }

    public func remove() {
        try? FileManager.default.removeItem(at: url)
    }
}
