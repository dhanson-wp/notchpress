import Foundation

/// OpenAI through the Responses API (`POST /v1/responses`), OpenAI's recommended text API.
struct OpenAIResponsesProvider: AIProvider {
    let apiKey: String
    let model: String
    let http: ProviderHTTP

    init(apiKey: String, model: String, baseURL: URL, session: URLSession) {
        self.apiKey = apiKey; self.model = model
        self.http = ProviderHTTP(providerName: "OpenAI", isLocal: false, baseURL: baseURL, session: session)
    }

    private var headers: [String: String] { ["Authorization": "Bearer \(apiKey)"] }

    func complete(_ request: AIRequest) async throws -> String {
        var parts: [[String: Any]] = [["type": "input_text", "text": request.prompt]]
        if let image = request.imageData {
            parts.append(["type": "input_image", "image_url": ImageSupport.dataURL(image, mimeType: request.imageMimeType)])
        }
        var body: [String: Any] = [
            "model": model,
            "input": [["role": "user", "content": parts]],
            // Reasoning models spend part of this on thinking, so leave room.
            "max_output_tokens": max(request.maxTokens, 2048),
            "store": false,
        ]
        if !request.system.isEmpty { body["instructions"] = request.system }

        let (data, response) = try await http.post("/responses", json: body, headers: headers)
        guard (200..<300).contains(response.statusCode) else {
            if response.statusCode == 400, request.imageData != nil,
               let m = ProviderHTTP.errorMessage(in: data)?.lowercased(), m.contains("image") {
                throw AIError.imagesNotSupported(provider: "OpenAI", model: model)
            }
            throw http.mapError(data, response, model: model)
        }
        guard let obj = ProviderHTTP.json(data) else { throw AIError.emptyResponse(provider: "OpenAI") }
        var texts: [String] = []
        var refused = false
        for item in obj["output"] as? [[String: Any]] ?? [] where item["type"] as? String == "message" {
            for part in item["content"] as? [[String: Any]] ?? [] {
                switch part["type"] as? String {
                case "output_text": if let t = part["text"] as? String { texts.append(t) }
                case "refusal": refused = true
                default: break
                }
            }
        }
        let text = texts.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            if refused { throw AIError.declined(provider: "OpenAI") }
            throw AIError.emptyResponse(provider: "OpenAI")
        }
        return text
    }

    func listModels() async throws -> [String] {
        let (data, response) = try await http.get("/models", headers: headers)
        guard (200..<300).contains(response.statusCode) else { throw http.mapError(data, response, model: model) }
        let items = ProviderHTTP.json(data)?["data"] as? [[String: Any]] ?? []
        return items.compactMap { $0["id"] as? String }.sorted()
    }
}

/// OpenRouter and LM Studio, which both speak the OpenAI Chat Completions format.
struct OpenAICompatibleProvider: AIProvider {
    let kind: AIProviderKind
    let apiKey: String?
    let model: String
    let http: ProviderHTTP

    init(kind: AIProviderKind, apiKey: String?, model: String, baseURL: URL, session: URLSession) {
        self.kind = kind; self.apiKey = apiKey; self.model = model
        self.http = ProviderHTTP(providerName: kind.displayName, isLocal: kind.isLocal, baseURL: baseURL, session: session)
    }

    private var headers: [String: String] {
        var h: [String: String] = [:]
        if let apiKey { h["Authorization"] = "Bearer \(apiKey)" }
        if kind == .openRouter { h["X-Title"] = "NotchPress" }
        return h
    }

    func complete(_ request: AIRequest) async throws -> String {
        var messages: [[String: Any]] = []
        if !request.system.isEmpty { messages.append(["role": "system", "content": request.system]) }
        if let image = request.imageData {
            messages.append(["role": "user", "content": [
                ["type": "text", "text": request.prompt],
                ["type": "image_url", "image_url": ["url": ImageSupport.dataURL(image, mimeType: request.imageMimeType)]],
            ]])
        } else {
            messages.append(["role": "user", "content": request.prompt])
        }
        let body: [String: Any] = ["model": model, "messages": messages, "max_tokens": request.maxTokens, "stream": false]

        let (data, response) = try await http.post("/chat/completions", json: body, headers: headers)
        guard (200..<300).contains(response.statusCode) else {
            if request.imageData != nil, (400..<500).contains(response.statusCode),
               let m = ProviderHTTP.errorMessage(in: data)?.lowercased(),
               m.contains("image") || m.contains("vision") || m.contains("modalit") {
                throw AIError.imagesNotSupported(provider: kind.displayName, model: model)
            }
            throw http.mapError(data, response, model: model)
        }
        guard let obj = ProviderHTTP.json(data) else { throw AIError.emptyResponse(provider: kind.displayName) }
        // OpenRouter can return 200 with an error object.
        if let err = obj["error"] as? [String: Any], let m = err["message"] as? String {
            throw AIError.providerSaid(provider: kind.displayName, message: m)
        }
        let choices = obj["choices"] as? [[String: Any]] ?? []
        let message = choices.first?["message"] as? [String: Any]
        let text = stripThinking(message?["content"] as? String ?? "")
        guard !text.isEmpty else {
            if message?["refusal"] is String { throw AIError.declined(provider: kind.displayName) }
            throw AIError.emptyResponse(provider: kind.displayName)
        }
        return text
    }

    func listModels() async throws -> [String] {
        let (data, response) = try await http.get("/models", headers: headers)
        guard (200..<300).contains(response.statusCode) else { throw http.mapError(data, response, model: model) }
        let items = ProviderHTTP.json(data)?["data"] as? [[String: Any]] ?? []
        return items.compactMap { $0["id"] as? String }
    }
}

/// Ollama's native chat API at `/api/chat`.
struct OllamaProvider: AIProvider {
    let model: String
    let http: ProviderHTTP

    init(model: String, baseURL: URL, session: URLSession) {
        self.model = model
        self.http = ProviderHTTP(providerName: "Ollama", isLocal: true, baseURL: baseURL, session: session)
    }

    func complete(_ request: AIRequest) async throws -> String {
        var messages: [[String: Any]] = []
        if !request.system.isEmpty { messages.append(["role": "system", "content": request.system]) }
        var user: [String: Any] = ["role": "user", "content": request.prompt]
        if let image = request.imageData { user["images"] = [image.base64EncodedString()] }
        messages.append(user)
        let body: [String: Any] = [
            "model": model, "messages": messages, "stream": false,
            "options": ["num_predict": request.maxTokens],
        ]
        let (data, response) = try await http.post("/api/chat", json: body, headers: [:])
        guard (200..<300).contains(response.statusCode) else {
            if request.imageData != nil, let m = ProviderHTTP.errorMessage(in: data)?.lowercased(),
               m.contains("image") || m.contains("vision") {
                throw AIError.imagesNotSupported(provider: "Ollama", model: model)
            }
            throw http.mapError(data, response, model: model)
        }
        let obj = ProviderHTTP.json(data)
        let text = stripThinking((obj?["message"] as? [String: Any])?["content"] as? String ?? "")
        guard !text.isEmpty else { throw AIError.emptyResponse(provider: "Ollama") }
        return text
    }

    func listModels() async throws -> [String] {
        let (data, response) = try await http.get("/api/tags", headers: [:])
        guard (200..<300).contains(response.statusCode) else { throw http.mapError(data, response, model: model) }
        let items = ProviderHTTP.json(data)?["models"] as? [[String: Any]] ?? []
        return items.compactMap { ($0["name"] as? String) ?? ($0["model"] as? String) }
    }
}
