import Foundation

/// Turns loosely formatted model replies into clean values. Models are asked for strict output,
/// but they don't always comply, so this accepts JSON arrays (bare or fenced), JSON objects holding
/// an array, numbered or bulleted lists, plain lines, and strips quotes and surrounding chatter.
public enum OutputParser {
    /// Parses a list of short strings.
    /// - Parameter allowCommaSeparated: also split a single line on commas (useful for tags).
    public static func list(_ raw: String, allowCommaSeparated: Bool = false) -> [String] {
        let text = stripThinking(raw)
        if let fromJSON = jsonList(text) { return clean(fromJSON) }

        let body = unfenced(text)
        let lines = body.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        let marked = lines.compactMap(stripListMarker)
        var items: [String]
        if !marked.isEmpty {
            items = marked
        } else {
            items = lines.filter { !isChatter($0) }
            if allowCommaSeparated {
                items = items.map(dropShortLabel).flatMap { $0.components(separatedBy: ",") }
            }
        }
        return clean(items)
    }

    /// Parses a single block of text, such as proofread copy or a summary.
    /// Removes code fences, a leading "Here's the …:" line, and quotes wrapping the whole reply.
    public static func text(_ raw: String, unquote: Bool = true) -> String {
        var s = stripThinking(raw)
        var lines = s.components(separatedBy: "\n")
        if lines.count > 1, let first = lines.first, isPreamble(first.trimmingCharacters(in: .whitespaces)) {
            lines.removeFirst()
            while let f = lines.first, f.trimmingCharacters(in: .whitespaces).isEmpty { lines.removeFirst() }
            s = lines.joined(separator: "\n")
        }
        // Only a fence wrapping the whole reply is removed; fences inside the person's text stay.
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("```"), s.hasSuffix("```"), s.count > 6 { s = unfenced(s) }
        // A trailing sign-off line like "Let me know if you need anything else."
        var tail = s.components(separatedBy: "\n")
        if tail.count > 2, let last = tail.last?.lowercased(),
           last.hasPrefix("let me know") || last.hasPrefix("i hope") || last.hasPrefix("feel free") {
            tail.removeLast()
            s = tail.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return unquote ? unquoted(s) : s
    }

    /// Parses one sentence of alt text: one line, no "Image of" opener.
    public static func altText(_ raw: String) -> String {
        var s = text(raw)
        s = s.components(separatedBy: .newlines).first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
        s = s.trimmingCharacters(in: .whitespaces)
        if let colon = s.range(of: "alt text:", options: [.caseInsensitive, .anchored]) {
            s = String(s[colon.upperBound...]).trimmingCharacters(in: .whitespaces)
        }
        s = unquoted(s)
        let openers = ["an image of ", "a image of ", "image of ", "a picture of ", "picture of ", "a photo of ",
                       "photo of ", "a photograph of ", "photograph of ", "an image showing ", "image showing ",
                       "a photo showing ", "this image shows ", "the image shows ", "this is an image of "]
        for opener in openers where s.lowercased().hasPrefix(opener) {
            s = String(s.dropFirst(opener.count))
            break
        }
        if let first = s.first, first.isLowercase { s = first.uppercased() + s.dropFirst() }
        return s
    }

    // MARK: - Pieces

    static func jsonList(_ text: String) -> [String]? {
        let candidate = unfenced(text)
        if let v = decodeJSON(candidate) ?? bracketed(candidate).flatMap(decodeJSON) { return strings(in: v) }
        return nil
    }

    private static func bracketed(_ s: String) -> String? {
        guard let open = s.firstIndex(of: "["), let close = s.lastIndex(of: "]"), open < close else { return nil }
        return String(s[open...close])
    }

    private static func decodeJSON(_ s: String) -> Any? {
        guard let data = s.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }

    private static func strings(in value: Any) -> [String]? {
        if let arr = value as? [Any] {
            let out = arr.compactMap { item -> String? in
                if let s = item as? String { return s }
                if let n = item as? NSNumber { return n.stringValue }
                if let o = item as? [String: Any] {
                    for key in ["title", "tag", "name", "text", "value"] { if let s = o[key] as? String { return s } }
                }
                return nil
            }
            return out.isEmpty ? nil : out
        }
        if let obj = value as? [String: Any] {
            for (_, v) in obj.sorted(by: { $0.key < $1.key }) { if let found = strings(in: v), v is [Any] { return found } }
        }
        return nil
    }

    /// Returns the inside of the first ``` fence, or the text unchanged.
    static func unfenced(_ text: String) -> String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let open = t.range(of: "```") else { return t }
        let afterOpen = t[open.upperBound...]
        // Skip the language tag on the fence line.
        let bodyStart = afterOpen.firstIndex(of: "\n").map { afterOpen.index(after: $0) } ?? afterOpen.startIndex
        guard let close = t.range(of: "```", range: bodyStart..<t.endIndex) else {
            return String(t[bodyStart...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return String(t[bodyStart..<close.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// `- x`, `* x`, `• x`, `1. x`, `1) x`, `(1) x` → `x`. Nil for lines without a marker.
    static func stripListMarker(_ line: String) -> String? {
        var s = Substring(line)
        if let f = s.first, "-*•–·".contains(f) {
            s = s.dropFirst()
            guard s.first == " " || s.first == "\t" else { return nil }
            return s.trimmingCharacters(in: .whitespaces)
        }
        if s.first == "(" { s = s.dropFirst() }
        let digits = s.prefix { $0.isNumber }
        guard !digits.isEmpty, digits.count <= 2 else { return nil }
        s = s.dropFirst(digits.count)
        guard let p = s.first, ".):".contains(p) else { return nil }
        s = s.dropFirst()
        let rest = s.trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? nil : rest
    }

    /// "Tags: a, b" → "a, b". Only for short labels, so real content with a colon survives.
    static func dropShortLabel(_ line: String) -> String {
        guard let colon = line.range(of: ": ") else { return line }
        let label = line[..<colon.lowerBound]
        guard label.split(separator: " ").count <= 3, !label.contains(",") else { return line }
        return String(line[colon.upperBound...])
    }

    static func isChatter(_ line: String) -> Bool {
        let l = line.lowercased()
        if l.hasSuffix(":") { return true }
        let openers = ["here are", "here is", "here's", "sure", "certainly", "of course", "okay", "ok,", "i hope", "let me know"]
        return openers.contains { l.hasPrefix($0) }
    }

    /// A model's lead-in to single-text output. Stricter than `isChatter` so a real first line ending in ":" survives.
    static func isPreamble(_ line: String) -> Bool {
        let l = line.lowercased()
        let openers = ["here are", "here is", "here's", "sure", "certainly", "of course", "okay", "ok,"]
        if openers.contains(where: { l.hasPrefix($0) }) { return true }
        let words = ["corrected", "proofread", "revised", "summary", "fixed version", "alt text"]
        return l.hasSuffix(":") && words.contains { l.contains($0) }
    }

    static func unquoted(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        let pairs: [(Character, Character)] = [("\"", "\""), ("“", "”"), ("'", "'"), ("‘", "’"), ("«", "»"), ("`", "`")]
        var changed = true
        while changed, t.count >= 2 {
            changed = false
            for (open, close) in pairs where t.first == open && t.last == close {
                let inner = t.dropFirst().dropLast()
                // Don't strip when the quotes belong to separate phrases ("a" and "b").
                if inner.contains(open) || (open != close && inner.contains(close)) { continue }
                t = String(inner).trimmingCharacters(in: .whitespaces)
                changed = true
                break
            }
        }
        return t
    }

    private static func clean(_ items: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for item in items {
            var s = unquoted(item)
            // Markdown emphasis around a whole item.
            while s.hasPrefix("**") && s.hasSuffix("**") && s.count > 4 { s = String(s.dropFirst(2).dropLast(2)) }
            s = unquoted(s)
            if s.hasPrefix("#") && !s.hasPrefix("# ") && !s.dropFirst().contains(" ") { s = String(s.dropFirst()) }
            s = s.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !s.isEmpty, seen.insert(s.lowercased()).inserted else { continue }
            out.append(s)
        }
        return out
    }
}
