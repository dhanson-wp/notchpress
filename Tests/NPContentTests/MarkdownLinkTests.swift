import Foundation
import Testing
@testable import NPContent

struct MarkdownLinkTests {
    @Test func findsLinksWithTheirRanges() {
        let text = "Read [my post](https://example.com/a) and [this](https://b.org)."
        let links = MarkdownLink.links(in: text)
        #expect(links.count == 2)
        let ns = text as NSString
        #expect(ns.substring(with: links[0].range) == "[my post](https://example.com/a)")
        #expect(ns.substring(with: links[0].textRange) == "my post")
        #expect(links[0].href == "https://example.com/a")
        #expect(links[1].href == "https://b.org")
    }

    @Test func skipsImagesEscapesAndUnsafeLinks() {
        #expect(MarkdownLink.links(in: "![alt](https://x.com/a.png)").isEmpty)
        #expect(MarkdownLink.links(in: #"\[not](https://x.com)"#).isEmpty)
        #expect(MarkdownLink.links(in: "[x](javascript:alert(1))").isEmpty)
    }

    @Test func handlesParenthesesInURLsAndBracketsInText() {
        let text = #"See [the \[draft\] page](https://en.wikipedia.org/wiki/Notch_(display)) now"#
        let link = MarkdownLink.links(in: text).first
        #expect(link?.href == "https://en.wikipedia.org/wiki/Notch_(display)")
    }

    @Test func findsTheLinkASelectionIsIn() {
        let text = "Hi [there](https://x.com) you"
        // Caret inside the link text.
        #expect(MarkdownLink.link(containing: NSRange(location: 5, length: 0), in: text) != nil)
        // Selection of the link text.
        #expect(MarkdownLink.link(containing: NSRange(location: 4, length: 5), in: text) != nil)
        // Caret right after the closing parenthesis is outside.
        #expect(MarkdownLink.link(containing: NSRange(location: 25, length: 0), in: text) == nil)
        // A selection that runs past the link is outside.
        #expect(MarkdownLink.link(containing: NSRange(location: 0, length: 10), in: text) == nil)
    }

    @Test func makesLinksThatPublishAsAnchors() {
        let md = MarkdownLink.make(text: "a [b] c", href: "https://x.com/p")
        #expect(md == #"[a \[b\] c](https://x.com/p)"#)
        #expect(Markdown.inlineHTML(md) == #"<a href="https://x.com/p">a [b] c</a>"#)
        #expect(Markdown.inlineHTML(MarkdownLink.make(text: "**bold** words", href: "https://x.com")) == #"<a href="https://x.com"><strong>bold</strong> words</a>"#)
    }

    @Test func turnsTypedTextIntoHrefs() {
        #expect(MarkdownLink.href(from: " https://x.com/a ") == "https://x.com/a")
        #expect(MarkdownLink.href(from: "example.com/page") == "https://example.com/page")
        #expect(MarkdownLink.href(from: "me@example.com") == "mailto:me@example.com")
        #expect(MarkdownLink.href(from: "/about") == "/about")
        #expect(MarkdownLink.href(from: "mailto:me@example.com") == "mailto:me@example.com")
        #expect(MarkdownLink.href(from: "https://x.com/a b") == "https://x.com/a%20b")
        #expect(MarkdownLink.href(from: "https://x.com/a_(b)") == "https://x.com/a_%28b%29")
        #expect(MarkdownLink.href(from: "hello") == nil)
        #expect(MarkdownLink.href(from: "") == nil)
        #expect(MarkdownLink.href(from: "javascript:alert(1)") == nil)
    }

    @Test func pastedHrefOnlyTakesLoneLinks() {
        #expect(MarkdownLink.pastedHref("https://x.com/a\n") == "https://x.com/a")
        #expect(MarkdownLink.pastedHref("mailto:me@x.com") == "mailto:me@x.com")
        #expect(MarkdownLink.pastedHref("see https://x.com") == nil)
        #expect(MarkdownLink.pastedHref("just words") == nil)
    }
}
