import Foundation
import NPCore

/// A parsed block, shaped like the result of `parse_blocks()`.
struct ParsedBlock: Equatable {
    enum Piece: Equatable {
        case html(String)
        /// Index into `children`.
        case child(Int)
    }

    /// Full name with namespace, such as `core/paragraph`. Nil for freeform (non-block) HTML.
    var name: String?
    var attrs: [String: JSONValue]
    var pieces: [Piece]
    var children: [ParsedBlock]

    /// The block's own HTML, without inner blocks.
    var innerHTML: String {
        pieces.reduce(into: "") { s, p in if case .html(let h) = p { s += h } }
    }

    /// HTML after the last inner block (for example a quote's `<cite>`).
    var trailingHTML: String {
        guard let last = pieces.lastIndex(where: { if case .child = $0 { true } else { false } }) else { return innerHTML }
        return pieces[(last + 1)...].reduce(into: "") { s, p in if case .html(let h) = p { s += h } }
    }
}

/// A block grammar parser following `WP_Block_Parser`'s delimiter rules.
enum BlockParser {
    // The tokenizer from WP_Block_Parser::next_token().
    private static let delimiter = try! NSRegularExpression(
        pattern: #"<!--\s+(?<closer>/)?wp:(?<namespace>[a-z][a-z0-9_-]*/)?(?<name>[a-z][a-z0-9_-]*)\s+(?<attrs>\{(?:(?:[^}]+|\}+(?=\})|(?!\}\s+/?-->).)*+)?\}\s+)?(?<void>/)?-->"#,
        options: [.dotMatchesLineSeparators])

    /// Parses markup into top-level blocks. `wellFormed` is false when delimiters didn't balance
    /// or attributes weren't valid JSON.
    static func parse(_ document: String) -> (blocks: [ParsedBlock], wellFormed: Bool) {
        let ns = document as NSString
        var top: [ParsedBlock] = []
        var stack: [ParsedBlock] = []
        var wellFormed = true
        var cursor = 0

        func appendHTML(_ s: String) {
            guard !s.isEmpty else { return }
            if stack.isEmpty {
                top.append(ParsedBlock(name: nil, attrs: [:], pieces: [.html(s)], children: []))
            } else {
                stack[stack.count - 1].pieces.append(.html(s))
            }
        }
        func appendBlock(_ b: ParsedBlock) {
            if stack.isEmpty {
                top.append(b)
            } else {
                stack[stack.count - 1].children.append(b)
                stack[stack.count - 1].pieces.append(.child(stack[stack.count - 1].children.count - 1))
            }
        }

        for m in delimiter.matches(in: document, range: NSRange(location: 0, length: ns.length)) {
            appendHTML(ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor)))
            cursor = m.range.location + m.range.length

            func group(_ n: String) -> String? {
                let r = m.range(withName: n)
                return r.location == NSNotFound ? nil : ns.substring(with: r)
            }
            let namespace = group("namespace").map { String($0.dropLast()) } ?? "core"
            let name = "\(namespace)/\(group("name") ?? "")"
            var attrs: [String: JSONValue] = [:]
            if let raw = group("attrs")?.trimmingCharacters(in: .whitespacesAndNewlines) {
                if let data = raw.data(using: .utf8), let v = try? JSONDecoder().decode([String: JSONValue].self, from: data) {
                    attrs = v
                } else {
                    wellFormed = false
                }
            }

            if group("closer") != nil {
                guard let idx = stack.lastIndex(where: { $0.name == name }) else { wellFormed = false; continue }
                if idx != stack.count - 1 { wellFormed = false }
                while stack.count > idx + 1 { let b = stack.removeLast(); appendBlock(b) }
                let b = stack.removeLast()
                appendBlock(b)
            } else if group("void") != nil {
                appendBlock(ParsedBlock(name: name, attrs: attrs, pieces: [], children: []))
            } else {
                stack.append(ParsedBlock(name: name, attrs: attrs, pieces: [], children: []))
            }
        }
        appendHTML(ns.substring(from: cursor))
        if !stack.isEmpty {
            wellFormed = false
            while let b = stack.popLast() { appendBlock(b) }
        }
        // Whitespace between top-level blocks is not content.
        top.removeAll { $0.name == nil && $0.innerHTML.allSatisfy(\.isWhitespace) }
        return (top, wellFormed)
    }
}
