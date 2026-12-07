import Foundation
import NPCore

/// Jetpack's "Auto-generate metadata" (Jetpack › SEO › AI SEO Enhancer).
///
/// Jetpack only runs this in the block editor: its pre-publish panel asks Jetpack AI for an SEO
/// title and description and writes them into the post before it is saved. Nothing runs on the
/// server when a post is published through the REST API, so a post sent from NotchPress would go
/// out without them. NotchPress does the same thing the editor does, through the same endpoints,
/// and only when the site has the setting on.
public struct JetpackSEOAutoSettings: Equatable, Sendable {
    /// Whether "Automatically generate SEO title, SEO description, and image alt text" is on.
    public var enabled: Bool
    /// The site's language, such as `en_US`, so the text matches the site.
    public var language: String?
    public init(enabled: Bool, language: String? = nil) { self.enabled = enabled; self.language = language }
}

/// What Jetpack AI wrote. A field is nil when it wasn't asked for or couldn't be written.
public struct GeneratedSEO: Equatable, Sendable {
    public var title: String?
    public var description: String?
    public init(title: String? = nil, description: String? = nil) { self.title = title; self.description = description }
}

extension WordPressClient {
    static let jetpackAIQueryURL = URL(string: "https://public-api.wordpress.com/wpcom/v2/jetpack-ai-query")!
    /// Enough of the post for a title and a description, without sending a whole long read.
    static let seoContentLimit = 12_000

    /// Reads the site's auto-generate setting. Anything that fails reads as off.
    public func jetpackSEOAutoSettings() async -> JetpackSEOAutoSettings {
        // The SEO package registers `ai_seo_enhancer_enabled` in core settings on every site kind.
        let settings = await optional { try await send("GET", "wp/v2", "settings") }
        let language = settings?["language"]?.flexString?.nilIfEmpty
        if let on = settings?["ai_seo_enhancer_enabled"]?.flexBool {
            return JetpackSEOAutoSettings(enabled: on, language: language)
        }
        // Older Jetpack keeps it only on the module's own options.
        if site.kind == .selfHosted,
           let module = await optional({ try await send("GET", "jetpack/v4", "module/seo-tools") }),
           let on = module["options"]?["ai_seo_enhancer_enabled"]?["current_value"]?.flexBool {
            return JetpackSEOAutoSettings(enabled: on, language: language)
        }
        return JetpackSEOAutoSettings(enabled: false, language: language)
    }

    /// A short-lived Jetpack AI token for this site and account.
    func jetpackAIToken() async throws -> String {
        let json: JSONValue
        switch site.kind {
        case .wpcom: json = try await send("POST", "wpcom/v2", "jetpack-openai-query/jwt")
        case .selfHosted: json = try await send("POST", "jetpack/v4", "jetpack-ai-jwt")
        }
        guard let token = json["token"]?.flexString?.nilIfEmpty else {
            throw WordPressError.unexpectedResponse(detail: "no Jetpack AI token")
        }
        return token
    }

    /// Asks Jetpack AI for the missing SEO title and description, the way the block editor does.
    /// Uses the site's Jetpack AI requests. Never throws: a field that couldn't be written is nil.
    public func generateSEO(content: String, postID: Int?, wantTitle: Bool, wantDescription: Bool,
                            language: String?) async -> GeneratedSEO {
        guard wantTitle || wantDescription else { return GeneratedSEO() }
        let text = String(content.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.seoContentLimit))
        guard !text.isEmpty, let token = try? await jetpackAIToken() else { return GeneratedSEO() }

        async let title: String? = wantTitle
            ? (try? await jetpackAIQuery(type: "seo-title", key: "titles", content: text, postID: postID, language: language, token: token))
            : nil
        async let description: String? = wantDescription
            ? (try? await jetpackAIQuery(type: "seo-meta-description", key: "descriptions", content: text, postID: postID, language: language, token: token))
            : nil
        return GeneratedSEO(title: await title, description: await description)
    }

    func jetpackAIQuery(type: String, key: String, content: String, postID: Int?, language: String?, token: String) async throws -> String {
        var body: [String: JSONValue] = [
            "messages": .array([.object([
                "role": "jetpack-ai",
                "context": .object(["type": .string(type), "content": .string(content), "count": 1]),
            ])]),
            "feature": "jetpack-seo-assistant",
            "language_code": .string(language ?? "en_US"),
            "stream": false,
        ]
        if let postID { body["postId"] = .number(Double(postID)) }

        var r = URLRequest(url: Self.jetpackAIQueryURL)
        r.httpMethod = "POST"
        r.timeoutInterval = 60
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        r.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONEncoder().encode(JSONValue.object(body))

        let (data, http) = try await raw(r)
        let json = try Self.decodeJSON(Self.check(data, http))
        // Errors can come back as 200 with a status inside.
        if let status = json["data"]?["status"]?.flexDouble, status > 200 {
            throw WordPressError.site(code: json["code"]?.flexString ?? "jetpack_ai_error",
                                      message: json["message"]?.flexString ?? "", status: Int(status))
        }
        guard let reply = json["choices"]?.arrayValue?.first?["message"]?["content"]?.flexString,
              let value = Self.parseSEOReply(reply, key: key) else {
            throw WordPressError.unexpectedResponse(detail: "no \(key) from Jetpack AI")
        }
        return value
    }

    /// Jetpack AI answers with JSON such as `{"titles":["…"]}`, sometimes inside a ``` fence.
    static func parseSEOReply(_ reply: String, key: String) -> String? {
        var s = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("```") {
            s = String(s.drop { $0 != "\n" }.dropFirst())
            if s.hasSuffix("```") { s = String(s.dropLast(3)) }
        }
        guard let json = try? JSONDecoder().decode(JSONValue.self, from: Data(s.utf8)) else { return nil }
        let value = json[key]?.arrayValue?.first?.flexString ?? json[key]?.flexString
        return value?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
    }
}

extension Draft {
    /// Whether Jetpack's auto-generate would fill something in on this send: the site has Jetpack
    /// SEO, the post is going out now or later (the editor runs it at publish, not on draft saves),
    /// and a field is still blank. Private posts are skipped. Fields the person wrote are never replaced.
    public func wantsGeneratedSEO(on caps: SiteCapabilities) -> (title: Bool, description: Bool) {
        guard caps.hasJetpackSEO else { return (false, false) }
        switch intent {
        case .publish, .schedule: break
        // Search engines never see private posts, and drafts get it when they're published.
        case .draft, .privatePost: return (false, false)
        }
        let blank = { (s: String) in s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return (blank(seoTitle), blank(seoDescription))
    }

    /// The post as plain text for Jetpack AI: title, shared link, body, quote citation, and media text.
    public var seoSourceText: String {
        var parts: [String] = []
        func add(_ s: String?) {
            if let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty { parts.append(t) }
        }
        add(title)
        if let url = linkURL {
            add(url.absoluteString)
            add(linkPreview?.title)
            add(linkPreview?.summary)
        }
        add(body.components(separatedBy: .newlines).filter { $0.trimmingCharacters(in: .whitespaces) != "[gallery]" }.joined(separator: "\n"))
        add(quoteCitation.isEmpty ? nil : "— " + quoteCitation)
        add(afterQuote)
        for m in media { add(m.caption); add(m.alt) }
        add(excerpt)
        return parts.joined(separator: "\n\n")
    }
}
