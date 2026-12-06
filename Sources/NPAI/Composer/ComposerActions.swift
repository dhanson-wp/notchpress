import Foundation
import NPCore

/// One-click helpers in the composer, run on whichever model the person brought.
public struct ComposerActions: Sendable {
    public let provider: AIProvider
    /// How much of a long body to send. Titles and tags don't need the whole thing.
    public var maxBodyCharacters = 12_000

    public init(provider: AIProvider) { self.provider = provider }

    /// Five short title options for the draft.
    public func titleIdeas(for draft: Draft) async throws -> [String] {
        let system = """
        You suggest titles for blog posts. Match the language and tone of the post. \
        Each title is short (under 70 characters), specific, and free of clickbait. \
        Reply with only a JSON array of exactly 5 strings, no other text.
        """
        let reply = try await provider.complete(AIRequest(system: system, prompt: describe(draft), maxTokens: 400))
        let titles = OutputParser.list(reply).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " .")) }
        return Array(titles.filter { !$0.isEmpty }.prefix(5))
    }

    /// Up to six tags, preferring tags the site already uses (returned in the site's spelling).
    public func suggestTags(for draft: Draft, existingTags: [String]) async throws -> [String] {
        let known = existingTags.prefix(300).joined(separator: ", ")
        let system = """
        You suggest tags for a blog post. Suggest at most 6 short, lowercase-unless-proper-noun tags. \
        Strongly prefer tags from the site's existing list when they fit; only invent a new tag when nothing in the list fits. \
        Reply with only a JSON array of strings, no other text.
        """
        var prompt = describe(draft)
        prompt += known.isEmpty ? "\n\nThe site has no tags yet." : "\n\nExisting site tags: \(known)"
        let reply = try await provider.complete(AIRequest(system: system, prompt: prompt, maxTokens: 300))
        return Self.normalizeTags(OutputParser.list(reply, allowCommaSeparated: true), existing: existingTags)
    }

    /// One sentence of alt text describing the image.
    public func altText(imageData: Data, mimeType: String, context: String?) async throws -> String {
        let system = """
        You write alt text for images on a blog. Write one plain sentence, under 150 characters, \
        describing what matters in the image for someone who can't see it. \
        Don't start with "Image of", "Picture of" or "Photo of". Reply with only the sentence.
        """
        var prompt = "Write alt text for this image."
        if let context, !context.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            prompt += "\n\nIt goes with this post:\n\(context.prefix(2000))"
        }
        let reply = try await provider.complete(
            AIRequest(system: system, prompt: prompt, imageData: imageData, imageMimeType: mimeType, maxTokens: 200))
        return OutputParser.altText(reply)
    }

    /// Fixes typos and grammar only. Keeps the voice, wording, Markdown, and line breaks.
    public func proofread(_ text: String) async throws -> String {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return text }
        let system = """
        You are a careful proofreader. Fix spelling, typos, punctuation, and clear grammar mistakes only. \
        Do not rephrase, reorder, shorten, or change the tone, word choice, or voice. \
        Keep all Markdown, links, emoji, and line breaks exactly as they are. \
        If nothing needs fixing, return the text unchanged. \
        Reply with only the corrected text, with no quotes, notes, or explanations.
        """
        let prompt = "Proofread this text:\n\n<text>\n\(text)\n</text>"
        let reply = try await provider.complete(
            AIRequest(system: system, prompt: prompt, maxTokens: max(512, text.count / 2 + 256)))
        var out = OutputParser.text(reply, unquote: !Self.isQuoted(text))
        if out.hasPrefix("<text>") { out = String(out.dropFirst(6)) }
        if out.hasSuffix("</text>") { out = String(out.dropLast(7)) }
        out = out.trimmingCharacters(in: .newlines)
        // Keep the person's leading and trailing whitespace.
        let lead = text.prefix { $0.isWhitespace }
        let trail = String(text.reversed().prefix { $0.isWhitespace }.reversed())
        return out.isEmpty ? text : lead + out.trimmingCharacters(in: .whitespacesAndNewlines) + trail
    }

    /// A neutral two-sentence summary of a linked page, for the note on a link post.
    public func summarizeLink(preview: LinkPreview, pageText: String?) async throws -> String {
        let system = """
        You summarize web pages for a link post on a blog. Write exactly 2 neutral, factual sentences \
        about what the page says. No opinions, no hype, no "This article". Reply with only the 2 sentences.
        """
        var prompt = "URL: \(preview.url.absoluteString)"
        if let t = preview.title { prompt += "\nTitle: \(t)" }
        if let s = preview.siteName { prompt += "\nSite: \(s)" }
        if let d = preview.summary { prompt += "\nDescription: \(d)" }
        if let pageText, !pageText.isEmpty { prompt += "\n\nPage text:\n\(pageText.prefix(maxBodyCharacters))" }
        let reply = try await provider.complete(AIRequest(system: system, prompt: prompt, maxTokens: 300))
        return OutputParser.text(reply).replacingOccurrences(of: "\n", with: " ")
    }

    // MARK: - Helpers

    func describe(_ draft: Draft) -> String {
        var parts = ["Post format: \(draft.format.rawValue)"]
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty { parts.append("Current title: \(title)") }
        if let url = draft.linkURL { parts.append("Linked URL: \(url.absoluteString)") }
        if let p = draft.linkPreview?.title { parts.append("Linked page title: \(p)") }
        if !draft.quoteCitation.isEmpty { parts.append("Quote citation: \(draft.quoteCitation)") }
        let body = draft.body.trimmingCharacters(in: .whitespacesAndNewlines)
        if !body.isEmpty {
            let clipped = body.count > maxBodyCharacters ? String(body.prefix(maxBodyCharacters)) + "\n[…]" : body
            parts.append("Post text:\n\(clipped)")
        }
        let after = draft.afterQuote.trimmingCharacters(in: .whitespacesAndNewlines)
        if draft.format == .quote, !after.isEmpty {
            let clipped = after.count > maxBodyCharacters ? String(after.prefix(maxBodyCharacters)) + "\n[…]" : after
            parts.append("Text after the quote:\n\(clipped)")
        }
        return parts.joined(separator: "\n")
    }

    static func normalizeTags(_ raw: [String], existing: [String]) -> [String] {
        var byLower: [String: String] = [:]
        for tag in existing { byLower[tag.lowercased()] = byLower[tag.lowercased()] ?? tag }
        var seen = Set<String>()
        var out: [String] = []
        for var tag in raw {
            tag = tag.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "#.")))
            guard !tag.isEmpty, tag.count <= 60 else { continue }
            let resolved = byLower[tag.lowercased()] ?? tag
            if seen.insert(resolved.lowercased()).inserted { out.append(resolved) }
            if out.count == 6 { break }
        }
        return out
    }

    static func isQuoted(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let f = t.first, let l = t.last, t.count >= 2 else { return false }
        return (f == "\"" && l == "\"") || (f == "“" && l == "”") || (f == "'" && l == "'")
    }
}
