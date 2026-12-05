import Foundation
import Testing
@testable import NPAI

private let png = Data([0x89, 0x50, 0x4E, 0x47])

@Suite struct AnthropicProviderTests {
    func make(_ handler: @escaping StubURLProtocol.Handler, model: String = "claude-haiku-5-5") throws -> (AIProvider, String) {
        let (session, id) = StubURLProtocol.session(handler)
        let p = try AIProviderFactory.make(AIProviderConfig(kind: .anthropic, model: model), apiKey: "sk-ant-test", session: session)
        return (p, id)
    }

    @Test func requestShapeAndParsing() async throws {
        let (p, id) = try make { _ in
            .json(["content": [["type": "thinking", "thinking": ""], ["type": "text", "text": "Hello "], ["type": "text", "text": "there"]],
                   "stop_reason": "end_turn"])
        }
        let out = try await p.complete(AIRequest(system: "Be brief.", prompt: "Hi", imageData: png, imageMimeType: "image/png", maxTokens: 300))
        #expect(out == "Hello there")
        let req = try #require(StubURLProtocol.requests(id).first)
        #expect(req.method == "POST")
        #expect(req.url.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(req.header("x-api-key") == "sk-ant-test")
        #expect(req.header("anthropic-version") == "2026-10-21")
        #expect(req.header("content-type") == "application/json")
        #expect(req.header("authorization") == nil)
        let body = req.json
        #expect(body["model"] as? String == "claude-haiku-5-5")
        #expect(body["system"] as? String == "Be brief.")
        #expect((body["max_tokens"] as? Int ?? 0) >= 4096)
        #expect((body["output_config"] as? [String: Any])?["effort"] as? String == "low")
        #expect(body["temperature"] == nil)
        let content = try #require(((body["messages"] as? [[String: Any]])?.first)?["content"] as? [[String: Any]])
        #expect(content[0]["type"] as? String == "image")
        let source = try #require(content[0]["source"] as? [String: Any])
        #expect(source["type"] as? String == "base64")
        #expect(source["media_type"] as? String == "image/png")
        #expect(source["data"] as? String == png.base64EncodedString())
        #expect(content[1]["type"] as? String == "text")
        #expect(content[1]["text"] as? String == "Hi")
    }

    @Test func olderModelsGetNoEffort() async throws {
        let (p, id) = try make({ _ in .json(["content": [["type": "text", "text": "ok"]]]) }, model: "claude-haiku-4-5")
        _ = try await p.complete(AIRequest(system: "", prompt: "Hi"))
        let body = try #require(StubURLProtocol.requests(id).first).json
        #expect(body["output_config"] == nil)
        #expect(body["system"] == nil)
    }

    @Test(arguments: [
        (401, #"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}"#, AIError.invalidAPIKey(provider: "Anthropic")),
        (404, #"{"type":"error","error":{"type":"not_found_error","message":"model: claude-nope"}}"#, AIError.modelNotFound(provider: "Anthropic", model: "claude-haiku-5-5")),
        (400, #"{"type":"error","error":{"type":"invalid_request_error","message":"max_tokens: too large"}}"#, AIError.providerSaid(provider: "Anthropic", message: "max_tokens: too large")),
        (529, #"{"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#, AIError.providerSaid(provider: "Anthropic", message: "Overloaded. Try again in a moment.")),
    ])
    func errorMapping(status: Int, body: String, expected: AIError) async throws {
        let (p, _) = try make { _ in StubResponse(status: status, body: Data(body.utf8)) }
        await #expect(throws: expected) { try await p.complete(AIRequest(system: "", prompt: "Hi")) }
    }

    @Test func rateLimitReadsRetryAfter() async throws {
        let (p, _) = try make { _ in .json(["error": ["type": "rate_limit_error", "message": "slow down"]], status: 429, headers: ["retry-after": "12"]) }
        await #expect(throws: AIError.rateLimited(provider: "Anthropic", retryAfterSeconds: 12)) {
            try await p.complete(AIRequest(system: "", prompt: "Hi"))
        }
    }

    @Test func refusalIsDeclined() async throws {
        let (p, _) = try make { _ in .json(["content": [], "stop_reason": "refusal"]) }
        await #expect(throws: AIError.declined(provider: "Anthropic")) { try await p.complete(AIRequest(system: "", prompt: "Hi")) }
    }

    @Test func listModels() async throws {
        let (p, id) = try make { _ in .json(["data": [["id": "claude-haiku-5-5"], ["id": "claude-opus-5-5"]], "has_more": false]) }
        #expect(try await p.listModels() == ["claude-haiku-5-5", "claude-opus-5-5"])
        let req = try #require(StubURLProtocol.requests(id).first)
        #expect(req.method == "GET")
        #expect(req.url.path() == "/v1/models")
        #expect(req.header("x-api-key") == "sk-ant-test")
    }

    @Test func missingKeyFailsBeforeNetwork() {
        #expect(throws: AIError.missingAPIKey(provider: "Anthropic")) {
            _ = try AIProviderFactory.make(AIProviderConfig(kind: .anthropic), apiKey: "  ")
        }
    }

    @Test func errorsNeverContainTheKey() async throws {
        let (p, _) = try make { _ in .json(["error": ["message": "bad"]], status: 401) }
        do { _ = try await p.complete(AIRequest(system: "", prompt: "Hi")); Issue.record("expected error") }
        catch { #expect(!error.localizedDescription.contains("sk-ant-test")) }
    }
}

@Suite struct OpenAIProviderTests {
    @Test func responsesRequestShapeAndParsing() async throws {
        let (session, id) = StubURLProtocol.session { _ in
            .json(["status": "completed", "output": [
                ["type": "reasoning", "summary": []],
                ["type": "message", "role": "assistant", "content": [["type": "output_text", "text": "A dog on a beach.", "annotations": []]]],
            ]])
        }
        let p = try AIProviderFactory.make(AIProviderConfig(kind: .openAI, model: "gpt-5.4-mini"), apiKey: "sk-test", session: session)
        let out = try await p.complete(AIRequest(system: "Alt text.", prompt: "Describe", imageData: png, imageMimeType: "image/png", maxTokens: 200))
        #expect(out == "A dog on a beach.")
        let req = try #require(StubURLProtocol.requests(id).first)
        #expect(req.url.absoluteString == "https://api.openai.com/v1/responses")
        #expect(req.header("authorization") == "Bearer sk-test")
        let body = req.json
        #expect(body["model"] as? String == "gpt-5.4-mini")
        #expect(body["instructions"] as? String == "Alt text.")
        #expect(body["store"] as? Bool == false)
        #expect(body["max_output_tokens"] != nil)
        let input = try #require(body["input"] as? [[String: Any]])
        #expect(input[0]["role"] as? String == "user")
        let parts = try #require(input[0]["content"] as? [[String: Any]])
        #expect(parts[0]["type"] as? String == "input_text")
        #expect(parts[1]["type"] as? String == "input_image")
        #expect(parts[1]["image_url"] as? String == "data:image/png;base64,\(png.base64EncodedString())")
    }

    @Test func modelNotFound() async throws {
        let (session, _) = StubURLProtocol.session { _ in
            .json(["error": ["message": "The model `gpt-nope` does not exist or you do not have access to it.", "type": "invalid_request_error", "code": "model_not_found"]], status: 404)
        }
        let p = try AIProviderFactory.make(AIProviderConfig(kind: .openAI, model: "gpt-nope"), apiKey: "sk-test", session: session)
        await #expect(throws: AIError.modelNotFound(provider: "OpenAI", model: "gpt-nope")) {
            try await p.complete(AIRequest(system: "", prompt: "Hi"))
        }
    }

    @Test func listModelsSorted() async throws {
        let (session, id) = StubURLProtocol.session { _ in .json(["object": "list", "data": [["id": "b"], ["id": "a"]]]) }
        #expect(try await AIProviderFactory.listModels(kind: .openAI, apiKey: "sk-test", session: session) == ["a", "b"])
        #expect(StubURLProtocol.requests(id).first?.url.absoluteString == "https://api.openai.com/v1/models")
    }
}

@Suite struct OpenAICompatibleProviderTests {
    @Test func openRouterChatCompletions() async throws {
        let (session, id) = StubURLProtocol.session { _ in
            .json(["choices": [["message": ["role": "assistant", "content": "<think>hmm</think>\nFive titles"]]]])
        }
        let p = try AIProviderFactory.make(AIProviderConfig(kind: .openRouter, model: "anthropic/claude-haiku-5.5"), apiKey: "sk-or", session: session)
        let out = try await p.complete(AIRequest(system: "S", prompt: "P", imageData: png, imageMimeType: "image/png", maxTokens: 99))
        #expect(out == "Five titles")
        let req = try #require(StubURLProtocol.requests(id).first)
        #expect(req.url.absoluteString == "https://openrouter.ai/api/v1/chat/completions")
        #expect(req.header("authorization") == "Bearer sk-or")
        #expect(req.header("x-title") == "NotchPress")
        let body = req.json
        #expect(body["max_tokens"] as? Int == 99)
        #expect(body["stream"] as? Bool == false)
        let messages = try #require(body["messages"] as? [[String: Any]])
        #expect(messages[0]["role"] as? String == "system")
        let parts = try #require(messages[1]["content"] as? [[String: Any]])
        #expect(parts[1]["type"] as? String == "image_url")
        #expect((parts[1]["image_url"] as? [String: Any])?["url"] as? String == "data:image/png;base64,\(png.base64EncodedString())")
    }

    @Test func openRouterErrorInsideOK() async throws {
        let (session, _) = StubURLProtocol.session { _ in .json(["error": ["message": "Provider returned error", "code": 502]]) }
        let p = try AIProviderFactory.make(AIProviderConfig(kind: .openRouter, model: "x/y"), apiKey: "sk-or", session: session)
        await #expect(throws: AIError.providerSaid(provider: "OpenRouter", message: "Provider returned error")) {
            try await p.complete(AIRequest(system: "", prompt: "Hi"))
        }
    }

    @Test func lmStudioNoKeyAndPlainContent() async throws {
        let (session, id) = StubURLProtocol.session { _ in .json(["choices": [["message": ["content": "ok"]]]]) }
        let p = try AIProviderFactory.make(AIProviderConfig(kind: .lmStudio, model: "qwen3-8b"), apiKey: nil, session: session)
        #expect(try await p.complete(AIRequest(system: "", prompt: "Hi")) == "ok")
        let req = try #require(StubURLProtocol.requests(id).first)
        #expect(req.url.absoluteString == "http://localhost:1234/v1/chat/completions")
        #expect(req.header("authorization") == nil)
        let messages = try #require(req.json["messages"] as? [[String: Any]])
        #expect(messages.count == 1)
        #expect(messages[0]["content"] as? String == "Hi")
    }

    @Test func lmStudioNotRunning() async throws {
        let (session, _) = StubURLProtocol.session { _ in .failure(.cannotConnectToHost) }
        let p = try AIProviderFactory.make(AIProviderConfig(kind: .lmStudio, model: "m"), apiKey: nil, session: session)
        await #expect(throws: AIError.localServerNotRunning(provider: "LM Studio", url: "http://localhost:1234/v1")) {
            try await p.complete(AIRequest(system: "", prompt: "Hi"))
        }
    }

    @Test func visionRejected() async throws {
        let (session, _) = StubURLProtocol.session { _ in .json(["error": ["message": "This model does not support image input"]], status: 400) }
        let p = try AIProviderFactory.make(AIProviderConfig(kind: .openRouter, model: "text/only"), apiKey: "k", session: session)
        await #expect(throws: AIError.imagesNotSupported(provider: "OpenRouter", model: "text/only")) {
            try await p.complete(AIRequest(system: "", prompt: "Hi", imageData: png, imageMimeType: "image/png"))
        }
    }
}

@Suite struct OllamaProviderTests {
    @Test func chatShape() async throws {
        let (session, id) = StubURLProtocol.session { _ in
            .json(["model": "llama3.2", "message": ["role": "assistant", "content": " A cat asleep. "], "done": true])
        }
        let p = try AIProviderFactory.make(AIProviderConfig(kind: .ollama, model: "llama3.2"), apiKey: nil, session: session)
        #expect(try await p.complete(AIRequest(system: "S", prompt: "P", imageData: png, imageMimeType: "image/png", maxTokens: 77)) == "A cat asleep.")
        let req = try #require(StubURLProtocol.requests(id).first)
        #expect(req.url.absoluteString == "http://localhost:11434/api/chat")
        let body = req.json
        #expect(body["stream"] as? Bool == false)
        #expect((body["options"] as? [String: Any])?["num_predict"] as? Int == 77)
        let messages = try #require(body["messages"] as? [[String: Any]])
        #expect(messages[0]["role"] as? String == "system")
        #expect(messages[1]["images"] as? [String] == [png.base64EncodedString()])
    }

    @Test func modelMissing() async throws {
        let (session, _) = StubURLProtocol.session { _ in .json(["error": "model \"nope\" not found, try pulling it first"], status: 404) }
        let p = try AIProviderFactory.make(AIProviderConfig(kind: .ollama, model: "nope"), apiKey: nil, session: session)
        await #expect(throws: AIError.modelNotFound(provider: "Ollama", model: "nope")) { try await p.complete(AIRequest(system: "", prompt: "Hi")) }
    }

    @Test func notRunning() async throws {
        let (session, _) = StubURLProtocol.session { _ in .failure(.cannotConnectToHost) }
        await #expect(throws: AIError.localServerNotRunning(provider: "Ollama", url: "http://localhost:11434")) {
            _ = try await AIProviderFactory.listModels(kind: .ollama, apiKey: nil, session: session)
        }
    }

    @Test func tags() async throws {
        let (session, id) = StubURLProtocol.session { _ in .json(["models": [["name": "llama3.2:latest"], ["name": "gemma3:4b"]]]) }
        #expect(try await AIProviderFactory.listModels(kind: .ollama, apiKey: nil, session: session) == ["llama3.2:latest", "gemma3:4b"])
        #expect(StubURLProtocol.requests(id).first?.url.path() == "/api/tags")
    }

    @Test func needsModel() {
        #expect(throws: AIError.noModelChosen(provider: "Ollama")) {
            _ = try AIProviderFactory.make(AIProviderConfig(kind: .ollama), apiKey: nil)
        }
    }
}

@Suite struct AppleOnDeviceTests {
    @Test func imagesRejected() async throws {
        let p = try AIProviderFactory.make(AIProviderConfig(kind: .appleOnDevice), apiKey: nil)
        await #expect(throws: AIError.imagesNotSupported(provider: "Apple Intelligence", model: "on-device")) {
            try await p.complete(AIRequest(system: "", prompt: "Hi", imageData: png, imageMimeType: "image/png"))
        }
        await #expect(throws: AIError.listingNotSupported) { try await p.listModels() }
    }

    @Test func messagesArePlain() {
        #expect(AIError.imagesNotSupported(provider: "Ollama", model: "m").localizedDescription.contains("can't read images"))
        #expect(AIError.notAvailableOnThisMac(reason: "x").localizedDescription.contains("isn't available on this Mac"))
    }
}
