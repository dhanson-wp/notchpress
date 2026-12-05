import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Apple's on-device model through the FoundationModels framework (macOS 26 and later, Apple Intelligence on).
struct AppleOnDeviceProvider: AIProvider {
    /// Why the model can't be used right now, or nil when it's ready.
    static var unavailableReason: String? {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return nil
            case .unavailable(.deviceNotEligible):
                return "This Mac doesn't support Apple Intelligence."
            case .unavailable(.appleIntelligenceNotEnabled):
                return "Turn on Apple Intelligence in System Settings to use it."
            case .unavailable(.modelNotReady):
                return "The model is still downloading. Try again in a little while."
            case .unavailable:
                return "macOS reports it as unavailable."
            }
        }
        return "It needs macOS 26 or later."
        #else
        return "This build of NotchPress was made without Apple's on-device model."
        #endif
    }

    func complete(_ request: AIRequest) async throws -> String {
        if request.imageData != nil {
            throw AIError.imagesNotSupported(provider: "Apple Intelligence", model: "on-device")
        }
        if let reason = Self.unavailableReason { throw AIError.notAvailableOnThisMac(reason: reason) }
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            return try await Self.respond(request)
        }
        #endif
        throw AIError.notAvailableOnThisMac(reason: "It needs macOS 26 or later.")
    }

    #if canImport(FoundationModels)
    @available(macOS 26.0, *)
    private static func respond(_ request: AIRequest) async throws -> String {
        let session = LanguageModelSession(instructions: request.system)
        do {
            let response = try await session.respond(
                to: request.prompt, options: GenerationOptions(maximumResponseTokens: request.maxTokens))
            let text = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { throw AIError.emptyResponse(provider: "Apple Intelligence") }
            return text
        } catch let error as LanguageModelSession.GenerationError {
            switch error {
            case .guardrailViolation, .refusal:
                throw AIError.declined(provider: "Apple Intelligence")
            case .exceededContextWindowSize:
                throw AIError.providerSaid(provider: "Apple Intelligence", message: "That's too much text for the on-device model.")
            case .rateLimited:
                throw AIError.rateLimited(provider: "Apple Intelligence", retryAfterSeconds: nil)
            default:
                throw AIError.providerSaid(provider: "Apple Intelligence", message: error.localizedDescription)
            }
        }
    }
    #endif
}
