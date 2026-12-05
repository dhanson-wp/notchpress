import Foundation

/// One request to a language model: a system prompt, a user prompt, and optionally one image.
public struct AIRequest: Sendable, Hashable {
    public var system: String
    public var prompt: String
    /// Raw image bytes, for alt text. Only some providers and models can read images.
    public var imageData: Data?
    /// Such as `image/jpeg` or `image/png`. Required when `imageData` is set.
    public var imageMimeType: String?
    public var maxTokens: Int

    public init(system: String, prompt: String, imageData: Data? = nil, imageMimeType: String? = nil, maxTokens: Int = 1024) {
        self.system = system; self.prompt = prompt
        self.imageData = imageData; self.imageMimeType = imageMimeType
        self.maxTokens = maxTokens
    }
}

/// A language model the person brought: their own API key, a local server, or Apple's on-device model.
public protocol AIProvider: Sendable {
    /// Sends one request and returns the model's text reply.
    func complete(_ request: AIRequest) async throws -> String
    /// Model ids for a settings picker. Providers without a cheap model list throw `AIError.listingNotSupported`.
    func listModels() async throws -> [String]
}

extension AIProvider {
    public func listModels() async throws -> [String] { throw AIError.listingNotSupported }
}

public enum AIProviderKind: String, Codable, Sendable, Hashable, CaseIterable, Identifiable {
    case anthropic, openAI, openRouter, ollama, lmStudio, appleOnDevice
    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .anthropic: "Anthropic"
        case .openAI: "OpenAI"
        case .openRouter: "OpenRouter"
        case .ollama: "Ollama"
        case .lmStudio: "LM Studio"
        case .appleOnDevice: "Apple Intelligence"
        }
    }

    /// Whether the person has to paste an API key for this provider.
    public var requiresAPIKey: Bool {
        switch self {
        case .anthropic, .openAI, .openRouter: true
        case .ollama, .lmStudio, .appleOnDevice: false
        }
    }

    /// Runs on this Mac (no data leaves it).
    public var isLocal: Bool {
        switch self {
        case .ollama, .lmStudio, .appleOnDevice: true
        case .anthropic, .openAI, .openRouter: false
        }
    }

    /// A small, fast model that suits the short composer tasks. Empty when the person must pick one.
    public var defaultModel: String {
        switch self {
        case .anthropic: "claude-haiku-5-5"
        case .openAI: "gpt-5.4-mini"
        case .openRouter: "anthropic/claude-haiku-5.5"
        case .ollama: ""
        case .lmStudio: ""
        case .appleOnDevice: "default"
        }
    }

    public var defaultBaseURL: URL? {
        switch self {
        case .anthropic: URL(string: "https://api.anthropic.com")
        case .openAI: URL(string: "https://api.openai.com/v1")
        case .openRouter: URL(string: "https://openrouter.ai/api/v1")
        case .ollama: URL(string: "http://localhost:11434")
        case .lmStudio: URL(string: "http://localhost:1234/v1")
        case .appleOnDevice: nil
        }
    }
}

public struct AIProviderConfig: Codable, Sendable, Hashable {
    public var kind: AIProviderKind
    public var model: String
    /// Overrides the provider's usual address, such as a remote Ollama box. Nil uses the default.
    public var baseURL: URL?

    public init(kind: AIProviderKind, model: String? = nil, baseURL: URL? = nil) {
        self.kind = kind
        self.model = model ?? kind.defaultModel
        self.baseURL = baseURL
    }

    public var resolvedBaseURL: URL? { baseURL ?? kind.defaultBaseURL }
}

public enum AIProviderFactory {
    public static func make(_ config: AIProviderConfig, apiKey: String?, session: URLSession = .shared) throws -> AIProvider {
        let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines)
        let usableKey = (key?.isEmpty == false) ? key : nil
        if config.kind.requiresAPIKey, usableKey == nil { throw AIError.missingAPIKey(provider: config.kind.displayName) }
        let model = config.model.trimmingCharacters(in: .whitespacesAndNewlines)
        if model.isEmpty, config.kind != .appleOnDevice { throw AIError.noModelChosen(provider: config.kind.displayName) }
        let base = config.resolvedBaseURL
        switch config.kind {
        case .anthropic:
            return AnthropicProvider(apiKey: usableKey!, model: model, baseURL: base!, session: session)
        case .openAI:
            return OpenAIResponsesProvider(apiKey: usableKey!, model: model, baseURL: base!, session: session)
        case .openRouter:
            return OpenAICompatibleProvider(kind: .openRouter, apiKey: usableKey, model: model, baseURL: base!, session: session)
        case .lmStudio:
            return OpenAICompatibleProvider(kind: .lmStudio, apiKey: usableKey, model: model, baseURL: base!, session: session)
        case .ollama:
            return OllamaProvider(model: model, baseURL: base!, session: session)
        case .appleOnDevice:
            return AppleOnDeviceProvider()
        }
    }

    /// Lists models without needing a model chosen first, for the settings picker.
    public static func listModels(kind: AIProviderKind, apiKey: String?, baseURL: URL? = nil, session: URLSession = .shared) async throws -> [String] {
        var config = AIProviderConfig(kind: kind, baseURL: baseURL)
        if config.model.isEmpty { config.model = "unused" }
        return try await make(config, apiKey: apiKey, session: session).listModels()
    }
}

/// Plain-language errors suitable for showing in the notch. They never include API keys.
public enum AIError: Error, LocalizedError, Sendable, Hashable {
    case missingAPIKey(provider: String)
    case invalidAPIKey(provider: String)
    case noModelChosen(provider: String)
    case modelNotFound(provider: String, model: String)
    case localServerNotRunning(provider: String, url: String)
    case rateLimited(provider: String, retryAfterSeconds: Int?)
    case providerSaid(provider: String, message: String)
    case imagesNotSupported(provider: String, model: String)
    case notAvailableOnThisMac(reason: String)
    case declined(provider: String)
    case network(String)
    case emptyResponse(provider: String)
    case listingNotSupported

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey(let p): "Add your \(p) API key in Settings to use this."
        case .invalidAPIKey(let p): "\(p) didn't accept your API key. Check it in Settings."
        case .noModelChosen(let p): "Pick a \(p) model in Settings first."
        case .modelNotFound(let p, let m): "\(p) doesn't have a model called \"\(m)\". Pick another in Settings."
        case .localServerNotRunning(let p, let url): "\(p) isn't running at \(url). Start it and try again."
        case .rateLimited(let p, let s):
            if let s { "\(p) says you're sending too many requests. Try again in \(s) seconds." }
            else { "\(p) says you're sending too many requests. Try again in a moment." }
        case .providerSaid(let p, let m): "\(p) said: \"\(m)\""
        case .imagesNotSupported(let p, let m): "This model can't read images (\(p), \(m)). Pick a model with vision in Settings."
        case .notAvailableOnThisMac(let r): "Apple's on-device model isn't available on this Mac. \(r)"
        case .declined(let p): "\(p) declined to answer this one."
        case .network(let m): "Couldn't reach the AI provider: \(m)"
        case .emptyResponse(let p): "\(p) sent back an empty answer. Try again."
        case .listingNotSupported: "This provider can't list its models. Type the model name instead."
        }
    }
}
