import Foundation

/// The light Markdown NotchPress accepts in a draft body, and its conversion to and from rich-text HTML.
enum Markdown {
    // MARK: Block structure

    enum Block: Equatable {
        /// Raw Markdown text; single newlines become `<br>`.
        case paragraph(String)
        case heading(level: Int, text: String)
        case list(ordered: Bool, items: [String])
        /// Paragraphs inside the quote, raw Markdown.
        case quote([String])
        case code(String)
        case separator
    }

    static func blocks(from body: String) -> [Block] {
        let lines = body.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        var out: [Block] = []
        var i = 0
        func isBlank(_ l: String) -> Bool { l.allSatisfy(\.isWhitespace) }

        while i < lines.count {
            let line = lines[i]
            if isBlank(line) { i += 1; continue }

            if isFence(line) {
                var code: [String] = []
                i += 1
                while i < lines.count, !isFence(lines[i]) || lines[i].trimmingCharacters(in: .whitespaces) != "```" {
                    code.append(lines[i]); i += 1
                }
                i += 1 // closing fence, or past the end
                out.append(.code(code.joined(separator: "\n")))
                continue
            }
            if isSeparator(line) { out.append(.separator); i += 1; continue }
            if let (level, text) = heading(line) {
                out.append(.heading(level: level, text: text.trimmingCharacters(in: .whitespaces)))
                i += 1
                continue
            }
            if let first = listItem(line) {
                var items = [first.text]
                i += 1
                while i < lines.count, !isBlank(lines[i]) {
                    if let next = listItem(lines[i]) {
                        guard next.ordered == first.ordered else { break }
                        items.append(next.text)
                    } else if isBlockStart(lines[i]) {
                        break
                    } else {
                        items[items.count - 1] += "\n" + lines[i]
                    }
                    i += 1
                }
                out.append(.list(ordered: first.ordered, items: items.map { $0.trimmingCharacters(in: .whitespaces) }))
                continue
            }
            if line.hasPrefix(">") {
                var inner: [String] = []
                while i < lines.count, lines[i].hasPrefix(">") {
                    var l = String(lines[i].dropFirst())
                    if l.hasPrefix(" ") { l.removeFirst() }
                    inner.append(l); i += 1
                }
                let paragraphs = inner.split(whereSeparator: { $0.allSatisfy(\.isWhitespace) })
                    .map { $0.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) }
                out.append(.quote(paragraphs))
                continue
            }
            var para = [line]
            i += 1
            while i < lines.count, !isBlank(lines[i]), !isBlockStart(lines[i]) {
                para.append(lines[i]); i += 1
            }
            out.append(.paragraph(para.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)))
        }
        return out
    }

    /// Paragraphs only, split on blank lines. Used inside quote posts.
    static func paragraphs(from body: String) -> [String] {
        body.replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .split(whereSeparator: { $0.allSatisfy(\.isWhitespace) })
            .map { $0.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    static func isFence(_ l: String) -> Bool { l.hasPrefix("```") }
    static func isSeparator(_ l: String) -> Bool { l.trimmingCharacters(in: .whitespaces) == "---" }

    static func heading(_ l: String) -> (Int, String)? {
        var level = 0
        var idx = l.startIndex
        while idx < l.endIndex, l[idx] == "#", level < 7 { level += 1; idx = l.index(after: idx) }
        guard (1...6).contains(level), idx < l.endIndex, l[idx] == " " else { return nil }
        let text = l[l.index(after: idx)...]
        guard !text.allSatisfy(\.isWhitespace) else { return nil }
        return (level, String(text))
    }

    static func listItem(_ l: String) -> (ordered: Bool, text: String)? {
        if l.hasPrefix("- ") || l.hasPrefix("* ") { return (false, String(l.dropFirst(2))) }
        let digits = l.prefix(while: \.isASCIIDigit)
        if !digits.isEmpty, digits.count <= 9 {
            let rest = l.dropFirst(digits.count)
            if rest.hasPrefix(". ") { return (true, String(rest.dropFirst(2))) }
        }
        return nil
    }

    static func isBlockStart(_ l: String) -> Bool {
        isFence(l) || isSeparator(l) || heading(l) != nil || listItem(l) != nil || l.hasPrefix(">")
    }

    // MARK: Inline: Markdown → HTML

    static let escapable: Set<Character> = Set("\\`*_{}[]()#+-.!>~|<:&\"'")

    /// Converts inline Markdown to rich-text HTML. Newlines become `<br>`.
    static func inlineHTML(_ markdown: String) -> String {
        render(Array(markdown), autolink: true)
    }

    private static func render(_ c: [Character], autolink: Bool) -> String {
        var out = ""
        var i = 0
        func esc(_ ch: Character) -> String { HTMLText.escapeText(String(ch)) }
        func isWordChar(_ ch: Character?) -> Bool { ch.map { $0.isLetter || $0.isNumber } ?? false }

        /// Index of the next unescaped occurrence of `delim` starting at `from`.
        func find(_ delim: [Character], from: Int, closing: ((Int) -> Bool)? = nil) -> Int? {
            var j = from
            while j + delim.count <= c.count {
                if c[j] == "\\" { j += 2; continue }
                if Array(c[j..<j + delim.count]) == delim, closing?(j) ?? true { return j }
                j += 1
            }
            return nil
        }

        while i < c.count {
            let ch = c[i]
            let prev: Character? = i > 0 ? c[i - 1] : nil
            let next: Character? = i + 1 < c.count ? c[i + 1] : nil

            if ch == "\\", let n = next, escapable.contains(n) {
                out += esc(n); i += 2; continue
            }
            if ch == "\n" { out += "<br>"; i += 1; continue }

            // Code spans are literal: no escapes or formatting inside.
            if ch == "`", i + 1 < c.count, let k = c[(i + 1)...].firstIndex(of: "`"), k > i + 1 {
                out += "<code>" + HTMLText.escapeText(String(c[(i + 1)..<k])) + "</code>"
                i = k + 1
                continue
            }

            if ch == "*", next == "*", let n2 = (i + 2 < c.count ? c[i + 2] : nil), !n2.isWhitespace,
               let j = find(["*", "*"], from: i + 3, closing: { !c[$0 - 1].isWhitespace }) {
                out += "<strong>" + render(Array(c[(i + 2)..<j]), autolink: autolink) + "</strong>"
                i = j + 2
                continue
            }

            if ch == "*" || ch == "_", !isWordChar(prev), let n = next, !n.isWhitespace, n != ch,
               let j = find([ch], from: i + 2, closing: { k in
                   !c[k - 1].isWhitespace && !isWordChar(k + 1 < c.count ? c[k + 1] : nil)
                       && !(ch == "*" && k + 1 < c.count && c[k + 1] == "*")
               }) {
                out += "<em>" + render(Array(c[(i + 1)..<j]), autolink: autolink) + "</em>"
                i = j + 1
                continue
            }

            if ch == "[", let (text, href, end) = link(c, at: i) {
                out += "<a href=\"\(HTMLText.escapeAttribute(href))\">" + render(text, autolink: false) + "</a>"
                i = end
                continue
            }

            if autolink, ch == "h", !isWordChar(prev), prev != "/", let end = bareURLEnd(c, at: i) {
                let url = String(c[i..<end])
                out += "<a href=\"\(HTMLText.escapeAttribute(url))\">\(HTMLText.escapeText(url))</a>"
                i = end
                continue
            }

            out += esc(ch)
            i += 1
        }
        return out
    }

    /// Parses `[text](href)` at `i`. Returns the text characters, the href, and the index after `)`.
    private static func link(_ c: [Character], at i: Int, allowEmptyText: Bool = false) -> ([Character], String, Int)? {
        var j = i + 1
        var depth = 0
        while j < c.count {
            if c[j] == "\\" { j += 2; continue }
            if c[j] == "[" { depth += 1 }
            if c[j] == "]" { if depth == 0 { break }; depth -= 1 }
            if c[j] == "\n" && j + 1 < c.count && c[j + 1] == "\n" { return nil }
            j += 1
        }
        guard j + 1 < c.count, c[j] == "]", c[j + 1] == "(", allowEmptyText || j > i + 1 else { return nil }
        var k = j + 2
        var parens = 0
        while k < c.count {
            let ch = c[k]
            if ch.isWhitespace { return nil }
            if ch == "(" { parens += 1 }
            if ch == ")" { if parens == 0 { break }; parens -= 1 }
            k += 1
        }
        guard k < c.count, k > j + 2 else { return nil }
        let href = String(c[(j + 2)..<k])
        let lower = href.lowercased()
        if lower.hasPrefix("javascript:") || lower.hasPrefix("data:") || lower.hasPrefix("vbscript:") { return nil }
        return (Array(c[(i + 1)..<j]), href, k + 1)
    }

    /// End index of a bare `http(s)://` URL starting at `i`, trimming trailing punctuation.
    static func bareURLEnd(_ c: [Character], at i: Int) -> Int? {
        let rest = String(c[i..<min(c.count, i + 8)]).lowercased()
        let scheme: Int
        if rest.hasPrefix("https://") { scheme = 8 } else if rest.hasPrefix("http://") { scheme = 7 } else { return nil }
        var end = i
        while end < c.count, !c[end].isWhitespace, c[end] != "<", c[end] != ">", c[end] != "\"" { end += 1 }
        // Trim trailing punctuation that is almost always sentence punctuation.
        while end > i + scheme {
            let last = c[end - 1]
            if ".,;:!?'*_".contains(last) { end -= 1; continue }
            if last == ")" {
                let span = c[i..<end]
                if span.filter({ $0 == "(" }).count < span.filter({ $0 == ")" }).count { end -= 1; continue }
            }
            break
        }
        return end > i + scheme ? end : nil
    }

    /// A paragraph that is a lone http(s) URL.
    static func loneURL(_ text: String) -> URL? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let chars = Array(t)
        guard !chars.isEmpty, let end = bareURLEnd(chars, at: 0), end == chars.count else { return nil }
        return URL(string: t)
    }

    /// A paragraph that is a lone `![alt](url)` image reference.
    static func mediaReference(_ text: String) -> (alt: String, url: String)? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.hasPrefix("!["), t.hasSuffix(")") else { return nil }
        let c = Array(t.dropFirst())
        guard let (alt, href, end) = link(c, at: 0, allowEmptyText: true), end == c.count else { return nil }
        return (unescape(String(alt)), href)
    }

    static func unescape(_ s: String) -> String {
        var out = ""
        var it = Array(s)[...]
        while let ch = it.popFirst() {
            if ch == "\\", let n = it.first, escapable.contains(n) { out.append(n); it.removeFirst() } else { out.append(ch) }
        }
        return out
    }

    // MARK: Inline: HTML → Markdown

    /// Converts rich-text HTML back to Markdown that `inlineHTML` turns into the same HTML.
    /// `lineStarts` escapes characters that would start a block at the beginning of a line.
    static func markdown(fromInlineHTML html: String, lineStarts: Bool) -> String {
        for mode in [EscapeMode.minimal, .full] {
            let md = convert(html, mode: mode, lineStarts: lineStarts)
            if inlineHTML(md) == html { return md }
        }
        return convert(html, mode: .full, lineStarts: lineStarts)
    }

    enum EscapeMode { case minimal, full }

    private static func convert(_ html: String, mode: EscapeMode, lineStarts: Bool) -> String {
        var out = ""
        var linkStack: [(href: String, start: String.Index)] = []
        var inCode = false
        let tagRegex = /<(\/?)([a-zA-Z][a-zA-Z0-9]*)([^>]*)>/
        var rest = html[...]

        func text(_ raw: Substring) -> String {
            let decoded = HTMLText.decodeEntities(String(raw))
            if inCode { return decoded }
            return escapeText(decoded, mode: mode)
        }

        while let m = rest.firstMatch(of: tagRegex) {
            out += text(rest[rest.startIndex..<m.range.lowerBound])
            let closing = !m.1.isEmpty
            let name = m.2.lowercased()
            switch (name, closing) {
            case ("strong", _), ("b", _): out += "**"
            case ("em", _), ("i", _): out += "_"
            case ("code", false): out += "`"; inCode = true
            case ("code", true): out += "`"; inCode = false
            case ("br", _): out += "\n"
            case ("a", false):
                let href = m.3.firstMatch(of: /href="([^"]*)"/).map { HTMLText.decodeEntities(String($0.1)) } ?? ""
                out += "["
                linkStack.append((href, out.endIndex))
            case ("a", true):
                if let (href, start) = linkStack.popLast() {
                    let inner = String(out[start...])
                    let plain = Markdown.unescape(inner)
                    if plain == href, loneURL(href) != nil, !inner.contains("\n") {
                        // Written as a bare URL; inlineHTML autolinks it.
                        out.removeSubrange(out.index(before: start)...)
                        out += href
                    } else {
                        out += "](\(href))"
                    }
                }
            default: break
            }
            rest = rest[m.range.upperBound...]
        }
        out += text(rest)

        guard lineStarts else { return out }
        return out.components(separatedBy: "\n").map(escapeLineStart).joined(separator: "\n")
    }

    private static func escapeText(_ s: String, mode: EscapeMode) -> String {
        var out = ""
        let chars = Array(s)
        for (i, ch) in chars.enumerated() {
            switch mode {
            case .minimal:
                if ch == "\\", i + 1 < chars.count, escapable.contains(chars[i + 1]) { out += "\\\\" } else if ch == "\\", i + 1 == chars.count { out += "\\\\" } else { out.append(ch) }
            case .full:
                if "\\`*_[]".contains(ch) { out += "\\" + String(ch) }
                else if ch == ":", i + 2 < chars.count, chars[i + 1] == "/", chars[i + 2] == "/" { out += "\\:" }
                else { out.append(ch) }
            }
        }
        return out
    }

    private static func escapeLineStart(_ line: String) -> String {
        guard isBlockStart(line) else { return line }
        if let item = listItem(line), item.ordered {
            let digits = line.prefix(while: \.isASCIIDigit)
            return digits + "\\" + line.dropFirst(digits.count)
        }
        return "\\" + line
    }
}

private extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}
