import Foundation

/// Shared request plumbing for the HTTP providers.
struct ProviderHTTP: Sendable {
    let providerName: String
    let isLocal: Bool
    let baseURL: URL
    let session: URLSession

    func url(_ path: String) -> URL {
        var s = baseURL.absoluteString
        while s.hasSuffix("/") { s.removeLast() }
        return URL(string: s + path)!
    }

    func post(_ path: String, json: [String: Any], headers: [String: String]) async throws -> (Data, HTTPURLResponse) {
        var req = URLRequest(url: url(path))
        req.httpMethod = "POST"
        req.timeoutInterval = isLocal ? 300 : 120
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        req.httpBody = try JSONSerialization.data(withJSONObject: json)
        return try await send(req)
    }

    func get(_ path: String, headers: [String: String]) async throws -> (Data, HTTPURLResponse) {
        var req = URLRequest(url: url(path))
        req.httpMethod = "GET"
        req.timeoutInterval = 30
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        return try await send(req)
    }

    private func send(_ req: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse else { throw AIError.network("No HTTP response.") }
            return (data, http)
        } catch let error as URLError {
            if isLocal, [.cannotConnectToHost, .cannotFindHost, .networkConnectionLost].contains(error.code) {
                throw AIError.localServerNotRunning(provider: providerName, url: baseURL.absoluteString)
            }
            switch error.code {
            case .cannotConnectToHost, .cannotFindHost:
                throw AIError.network("\(providerName) couldn't be reached.")
            case .notConnectedToInternet:
                throw AIError.network("This Mac is offline.")
            case .timedOut:
                throw AIError.network("\(providerName) took too long to answer.")
            default:
                throw AIError.network(error.localizedDescription)
            }
        }
    }

    /// Turns a non-2xx response into a plain-language error.
    func mapError(_ data: Data, _ response: HTTPURLResponse, model: String) -> AIError {
        let message = Self.errorMessage(in: data)
        let lower = message?.lowercased() ?? ""
        switch response.statusCode {
        case 401, 403:
            return .invalidAPIKey(provider: providerName)
        case 404:
            if lower.contains("model") || message == nil { return .modelNotFound(provider: providerName, model: model) }
            return .providerSaid(provider: providerName, message: message!)
        case 429:
            let retry = response.value(forHTTPHeaderField: "retry-after").flatMap { Int($0) }
            return .rateLimited(provider: providerName, retryAfterSeconds: retry)
        default:
            if lower.contains("model") && (lower.contains("not found") || lower.contains("does not exist")) {
                return .modelNotFound(provider: providerName, model: model)
            }
            if lower.contains("image") && (lower.contains("not support") || lower.contains("vision") || lower.contains("multimodal")) {
                return .imagesNotSupported(provider: providerName, model: model)
            }
            return .providerSaid(provider: providerName, message: message ?? "HTTP \(response.statusCode)")
        }
    }

    /// Finds the human-readable message in the common error body shapes:
    /// `{"error": {"message": ...}}`, `{"error": "..."}`, `{"message": "..."}`.
    static func errorMessage(in data: Data) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (text?.isEmpty == false && (text?.count ?? 0) < 300) ? text : nil
        }
        if let err = obj["error"] as? [String: Any], let m = err["message"] as? String { return m }
        if let err = obj["error"] as? String { return err }
        if let m = obj["message"] as? String { return m }
        return nil
    }

    static func json(_ data: Data) -> [String: Any]? {
        try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }
}

enum ImageSupport {
    static func dataURL(_ data: Data, mimeType: String?) -> String {
        "data:\(mimeType ?? "image/jpeg");base64,\(data.base64EncodedString())"
    }
}

/// Removes reasoning blocks some local models print before their answer.
func stripThinking(_ text: String) -> String {
    var s = text
    while let start = s.range(of: "<think>"), let end = s.range(of: "</think>", range: start.upperBound..<s.endIndex) {
        s.removeSubrange(start.lowerBound..<end.upperBound)
    }
    return s.trimmingCharacters(in: .whitespacesAndNewlines)
}
