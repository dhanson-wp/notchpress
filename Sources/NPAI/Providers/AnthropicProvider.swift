import Foundation

/// Claude through the Anthropic Messages API (`POST /v1/messages`) with the person's own API key.
struct AnthropicProvider: AIProvider {
    static let apiVersion = "2026-10-21"
    let apiKey: String
    let model: String
    let http: ProviderHTTP

    init(apiKey: String, model: String, baseURL: URL, session: URLSession) {
        self.apiKey = apiKey; self.model = model
        // The configured base is the API host; paths below start with /v1.
        self.http = ProviderHTTP(providerName: "Anthropic", isLocal: false, baseURL: baseURL, session: session)
    }

    private var headers: [String: String] {
        ["x-api-key": apiKey, "anthropic-version": Self.apiVersion]
    }

    /// Models that accept `output_config.effort`. Older ones reject the field.
    static func supportsEffort(_ model: String) -> Bool {
        let prefixes = ["claude-haiku-5", "claude-sonnet-5", "claude-opus-5", "claude-fable", "claude-mythos",
                        "claude-opus-4-6", "claude-opus-4-7", "claude-opus-4-8", "claude-sonnet-4-6"]
        return prefixes.contains { model.hasPrefix($0) }
    }

    func complete(_ request: AIRequest) async throws -> String {
        var content: [[String: Any]] = []
        if let image = request.imageData {
            content.append(["type": "image", "source": [
                "type": "base64", "media_type": request.imageMimeType ?? "image/jpeg", "data": image.base64EncodedString(),
            ]])
        }
        content.append(["type": "text", "text": request.prompt])
        var body: [String: Any] = [
            "model": model,
            // Current models think before answering and thinking counts toward max_tokens, so leave room.
            "max_tokens": max(request.maxTokens, 4096),
            "messages": [["role": "user", "content": content]],
        ]
        if !request.system.isEmpty { body["system"] = request.system }
        if Self.supportsEffort(model) { body["output_config"] = ["effort": "low"] }

        let (data, response) = try await http.post("/v1/messages", json: body, headers: headers)
        guard (200..<300).contains(response.statusCode) else {
            if response.statusCode == 400, request.imageData != nil,
               let m = ProviderHTTP.errorMessage(in: data)?.lowercased(), m.contains("image") {
                throw AIError.imagesNotSupported(provider: "Anthropic", model: model)
            }
            if response.statusCode == 529 { throw AIError.providerSaid(provider: "Anthropic", message: "Overloaded. Try again in a moment.") }
            throw http.mapError(data, response, model: model)
        }
        guard let obj = ProviderHTTP.json(data) else { throw AIError.emptyResponse(provider: "Anthropic") }
        if obj["stop_reason"] as? String == "refusal" { throw AIError.declined(provider: "Anthropic") }
        let blocks = obj["content"] as? [[String: Any]] ?? []
        let text = blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw AIError.emptyResponse(provider: "Anthropic") }
        return trimmed
    }

    func listModels() async throws -> [String] {
        let (data, response) = try await http.get("/v1/models?limit=1000", headers: headers)
        guard (200..<300).contains(response.statusCode) else { throw http.mapError(data, response, model: model) }
        let items = ProviderHTTP.json(data)?["data"] as? [[String: Any]] ?? []
        return items.compactMap { $0["id"] as? String }
    }
}
