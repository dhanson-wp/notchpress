import Foundation
import Testing
@testable import NPAI
import NPCore

@Suite struct OutputParserTests {
    @Test(arguments: [
        (#"["One", "Two", "Three"]"#, ["One", "Two", "Three"]),
        ("```json\n[\"One\", \"Two\"]\n```", ["One", "Two"]),
        ("Here are five titles:\n```\n[\"A\",\"B\"]\n```\nHope that helps!", ["A", "B"]),
        ("Sure! Here you go: [\"Alpha\", \"Beta\"] Enjoy.", ["Alpha", "Beta"]),
        (#"{"titles": ["X", "Y"]}"#, ["X", "Y"]),
        ("1. First idea\n2. \"Second idea\"\n3) Third idea", ["First idea", "Second idea", "Third idea"]),
        ("Here are some options:\n- **Bold one**\n* Starred\n• Bullet", ["Bold one", "Starred", "Bullet"]),
        ("“Curly quoted”\n'single'\nPlain", ["Curly quoted", "single", "Plain"]),
        ("<think>let me think</think>\n[\"After thinking\"]", ["After thinking"]),
        ("Dup\ndup\nDUP\nOther", ["Dup", "Other"]),
        ("1. 2026 in review\n2. 10 things", ["2026 in review", "10 things"]),
    ])
    func lists(input: String, expected: [String]) {
        #expect(OutputParser.list(input) == expected)
    }

    @Test(arguments: [
        ("swift, swiftui, mac apps", ["swift", "swiftui", "mac apps"]),
        ("Tags: #swift, #wordpress", ["swift", "wordpress"]),
        ("- swift\n- wordpress", ["swift", "wordpress"]),
        (#"["swift","wordpress"]"#, ["swift", "wordpress"]),
    ])
    func tagLists(input: String, expected: [String]) {
        #expect(OutputParser.list(input, allowCommaSeparated: true) == expected)
    }

    @Test(arguments: [
        ("Hello world.", "Hello world."),
        ("Here's the corrected text:\n\nHello world.", "Hello world."),
        ("```\nHello world.\n```", "Hello world."),
        ("\"Hello world.\"", "Hello world."),
        ("Line one.\n\nLine two.\n\nLet me know if you need anything else!", "Line one.\n\nLine two."),
        ("Things I learned:\n- one\n- two", "Things I learned:\n- one\n- two"),
        ("Use this:\n\n```swift\nlet x = 1\n```\n\nDone.", "Use this:\n\n```swift\nlet x = 1\n```\n\nDone."),
        ("\"Quote one\" and \"quote two\"", "\"Quote one\" and \"quote two\""),
    ])
    func singleText(input: String, expected: String) {
        #expect(OutputParser.text(input) == expected)
    }

    @Test(arguments: [
        ("Image of a golden retriever on a beach.", "A golden retriever on a beach."),
        ("Alt text: \"A photo of two mugs on a desk.\"", "Two mugs on a desk."),
        ("a red bicycle leaning on a wall", "A red bicycle leaning on a wall"),
        ("Sure! Here's the alt text:\nA bowl of ramen.", "A bowl of ramen."),
        ("The image shows a crowded train platform.", "A crowded train platform."),
    ])
    func altTexts(input: String, expected: String) {
        #expect(OutputParser.altText(input) == expected)
    }
}

@Suite struct ComposerActionsTests {
    func draft() -> Draft {
        var d = Draft(format: .standard)
        d.title = "Old title"
        d.body = "I rebuilt my blog with a notch app."
        return d
    }

    @Test func titleIdeasTakesFive() async throws {
        let stub = StubProvider("1. One.\n2. Two\n3. Three\n4. Four\n5. Five\n6. Six")
        let titles = try await ComposerActions(provider: stub).titleIdeas(for: draft())
        #expect(titles == ["One", "Two", "Three", "Four", "Five"])
        let req = try #require(stub.lastRequest)
        #expect(req.system.contains("JSON array"))
        #expect(req.prompt.contains("notch app"))
        #expect(req.prompt.contains("Old title"))
    }

    @Test func tagsPreferExistingSpelling() async throws {
        let stub = StubProvider(#"["swiftui", "WordPress", "notch", "macOS", "apps", "indie", "seventh"]"#)
        let tags = try await ComposerActions(provider: stub).suggestTags(for: draft(), existingTags: ["SwiftUI", "WordPress", "macOS"])
        #expect(tags == ["SwiftUI", "WordPress", "notch", "macOS", "apps", "indie"])
        #expect(stub.lastRequest?.prompt.contains("Existing site tags: SwiftUI, WordPress, macOS") == true)
    }

    @Test func altTextSendsImage() async throws {
        let stub = StubProvider("Image of a sunset over a lake.")
        let alt = try await ComposerActions(provider: stub).altText(imageData: Data([1, 2]), mimeType: "image/heic", context: "Weekend trip")
        #expect(alt == "A sunset over a lake.")
        #expect(stub.lastRequest?.imageData == Data([1, 2]))
        #expect(stub.lastRequest?.imageMimeType == "image/heic")
        #expect(stub.lastRequest?.prompt.contains("Weekend trip") == true)
    }

    @Test func proofreadKeepsMarkdownAndWhitespace() async throws {
        let original = "Teh **quick** fox.\n\n- item one\n"
        let stub = StubProvider("Here's the corrected text:\n\nThe **quick** fox.\n\n- item one")
        let fixed = try await ComposerActions(provider: stub).proofread(original)
        #expect(fixed == "The **quick** fox.\n\n- item one\n")
        #expect(stub.lastRequest?.system.contains("Markdown") == true)
    }

    @Test func proofreadKeepsQuotedInput() async throws {
        let stub = StubProvider("\"Hello, world.\"")
        #expect(try await ComposerActions(provider: stub).proofread("\"Helo, world.\"") == "\"Hello, world.\"")
    }

    @Test func proofreadSkipsEmpty() async throws {
        let stub = StubProvider()
        #expect(try await ComposerActions(provider: stub).proofread("  ") == "  ")
        #expect(stub.requests.isEmpty)
    }

    @Test func summarizeLink() async throws {
        let stub = StubProvider("Sure:\nThe page explains X.\nIt also covers Y.")
        let preview = LinkPreview(url: URL(string: "https://example.com/post")!, title: "A post", siteName: "Example")
        let out = try await ComposerActions(provider: stub).summarizeLink(preview: preview, pageText: "Body text")
        #expect(out == "The page explains X. It also covers Y.")
        #expect(stub.lastRequest?.prompt.contains("https://example.com/post") == true)
        #expect(stub.lastRequest?.prompt.contains("Body text") == true)
    }
}
