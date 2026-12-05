import Foundation

/// A parsed HTTP/1.1 request.
struct HTTPRequest: Sendable {
    var method: String
    var path: String
    var version: String
    /// Header names lowercased. Repeated headers are joined with ", ".
    var headers: [String: String]
    var body: Data

    var keepAlive: Bool {
        let connection = headers["connection"]?.lowercased() ?? ""
        if version == "HTTP/1.0" { return connection.contains("keep-alive") }
        return !connection.contains("close")
    }
}

enum HTTPParseError: Error, Equatable {
    case malformed
    case lengthRequired
    case tooLarge
    case unsupportedTransferEncoding
}

/// An incremental HTTP/1.1 request parser. Feed it bytes as they arrive; it returns complete requests,
/// including bodies split across several reads, and keeps leftover bytes for the next request on the connection.
struct HTTPRequestParser {
    static let maxHeaderBytes = 64 * 1024
    static let maxBodyBytes = 16 * 1024 * 1024

    private(set) var buffer = Data()

    mutating func append(_ data: Data) { buffer.append(data) }

    /// The next complete request, or nil when more bytes are needed.
    mutating func next() throws -> HTTPRequest? {
        let separator = Data("\r\n\r\n".utf8)
        guard let headerEnd = buffer.range(of: separator) else {
            if buffer.count > Self.maxHeaderBytes { throw HTTPParseError.tooLarge }
            return nil
        }
        guard let head = String(data: buffer[buffer.startIndex..<headerEnd.lowerBound], encoding: .utf8) else {
            throw HTTPParseError.malformed
        }
        var lines = head.components(separatedBy: "\r\n")
        // Tolerate stray blank lines before the request line (RFC 9112 §2.2).
        while lines.first?.isEmpty == true { lines.removeFirst() }
        guard let requestLine = lines.first else { throw HTTPParseError.malformed }
        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count == 3, parts[2].hasPrefix("HTTP/1.") else { throw HTTPParseError.malformed }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { throw HTTPParseError.malformed }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, !name.contains(" ") else { throw HTTPParseError.malformed }
            headers[name] = headers[name].map { "\($0), \(value)" } ?? value
        }

        if let te = headers["transfer-encoding"], te.lowercased() != "identity" {
            throw HTTPParseError.unsupportedTransferEncoding
        }
        let method = String(parts[0])
        var length = 0
        if let cl = headers["content-length"] {
            guard let n = Int(cl.split(separator: ",").first?.trimmingCharacters(in: .whitespaces) ?? ""), n >= 0 else {
                throw HTTPParseError.malformed
            }
            length = n
        } else if method == "POST" || method == "PUT" {
            throw HTTPParseError.lengthRequired
        }
        if length > Self.maxBodyBytes { throw HTTPParseError.tooLarge }

        let bodyStart = headerEnd.upperBound
        guard buffer.distance(from: bodyStart, to: buffer.endIndex) >= length else { return nil } // body still arriving
        let bodyEnd = buffer.index(bodyStart, offsetBy: length)
        let body = Data(buffer[bodyStart..<bodyEnd])
        buffer = Data(buffer[bodyEnd...])
        return HTTPRequest(method: method, path: String(parts[1]), version: String(parts[2]), headers: headers, body: body)
    }
}

/// Serializes an HTTP/1.1 response.
struct HTTPResponse: Sendable {
    var status: Int
    var headers: [(String, String)] = []
    var body: Data = Data()

    static func reason(_ status: Int) -> String {
        switch status {
        case 200: "OK"
        case 202: "Accepted"
        case 400: "Bad Request"
        case 401: "Unauthorized"
        case 403: "Forbidden"
        case 404: "Not Found"
        case 405: "Method Not Allowed"
        case 411: "Length Required"
        case 413: "Content Too Large"
        case 415: "Unsupported Media Type"
        case 500: "Internal Server Error"
        case 501: "Not Implemented"
        default: "Status"
        }
    }

    func serialized(keepAlive: Bool) -> Data {
        var head = "HTTP/1.1 \(status) \(Self.reason(status))\r\n"
        for (k, v) in headers { head += "\(k): \(v)\r\n" }
        head += "Content-Length: \(body.count)\r\n"
        head += "Connection: \(keepAlive ? "keep-alive" : "close")\r\n\r\n"
        var data = Data(head.utf8)
        data.append(body)
        return data
    }
}
