import Foundation
import NPCore
import Testing
@testable import NPWordPress

@Suite struct JetpackSEOTests {
    static let aiReply = #"""
    {"choices":[{"message":{"content":"```json\n{\"titles\":[\"A sharp title\"]}\n```"}}]}
    """#

    @Test func readsTheSettingFromCoreSettings() async throws {
        let stub = Stub(routes: ["GET /wp/v2/settings": .json(#"{"ai_seo_enhancer_enabled":true,"language":"de_DE"}"#)])
        let s = await Fixtures.client(Fixtures.selfHosted, stub).jetpackSEOAutoSettings()
        #expect(s == JetpackSEOAutoSettings(enabled: true, language: "de_DE"))
    }

    @Test func fallsBackToTheModuleOptions() async throws {
        let stub = Stub(routes: [
            "GET /wp/v2/settings": .json(#"{"title":"Site"}"#),
            "GET /jetpack/v4/module/seo-tools": .json(#"{"options":{"ai_seo_enhancer_enabled":{"current_value":true}}}"#),
        ])
        #expect(await Fixtures.client(Fixtures.selfHosted, stub).jetpackSEOAutoSettings().enabled)
    }

    @Test func offWhenNothingSaysOn() async throws {
        let stub = Stub(routes: [:])
        #expect(await Fixtures.client(Fixtures.wpcom, stub).jetpackSEOAutoSettings().enabled == false)
    }

    @Test func generatesOnWordPressCom() async throws {
        let stub = Stub { req in
            let path = Stub.route(of: req.url)
            if path.hasSuffix("/wpcom/v2/sites/12345/jetpack-openai-query/jwt") { return .json(#"{"token":"jwt-1"}"#) }
            if path == "/wpcom/v2/jetpack-ai-query" {
                let type = req.bodyJSON?["messages"]?.arrayValue?.first?["context"]?["type"]?.stringValue
                return type == "seo-title" ? .json(JetpackSEOTests.aiReply)
                    : .json(#"{"choices":[{"message":{"content":"{\"descriptions\":[\"What it's about.\"]}"}}]}"#)
            }
            return .json("{}", status: 404)
        }
        let g = await Fixtures.client(Fixtures.wpcom, stub).generateSEO(content: "Hello world", postID: 9, wantTitle: true,
                                                                        wantDescription: true, language: "en_US")
        #expect(g == GeneratedSEO(title: "A sharp title", description: "What it's about."))

        let query = try #require(stub.requests.first { $0.url.path == "/wpcom/v2/jetpack-ai-query" })
        #expect(query.headers["Authorization"] == "Bearer jwt-1")
        let body = try #require(query.bodyJSON)
        #expect(body["feature"]?.stringValue == "jetpack-seo-assistant")
        #expect(body["postId"]?.intValue == 9)
        #expect(body["stream"]?.boolValue == false)
        #expect(body["messages"]?.arrayValue?.first?["role"]?.stringValue == "jetpack-ai")
        #expect(body["messages"]?.arrayValue?.first?["context"]?["content"]?.stringValue == "Hello world")
    }

    @Test func selfHostedGetsTheTokenFromJetpack() async throws {
        let stub = Stub { req in
            let path = Stub.route(of: req.url)
            if req.method == "POST", path.hasSuffix("/jetpack/v4/jetpack-ai-jwt") { return .json(#"{"token":"jwt-2","blog_id":"5"}"#) }
            if path == "/wpcom/v2/jetpack-ai-query" { return .json(JetpackSEOTests.aiReply) }
            return .json("{}", status: 404)
        }
        let g = await Fixtures.client(Fixtures.selfHosted, stub).generateSEO(content: "Hi", postID: nil, wantTitle: true,
                                                                            wantDescription: false, language: nil)
        #expect(g == GeneratedSEO(title: "A sharp title", description: nil))
        #expect(stub.requests.filter { $0.url.path == "/wpcom/v2/jetpack-ai-query" }.count == 1)
    }

    @Test func failuresLeaveFieldsEmpty() async throws {
        let stub = Stub { req in
            if Stub.route(of: req.url).hasSuffix("jetpack-openai-query/jwt") { return .json(#"{"token":"jwt"}"#) }
            return .json(#"{"code":"error_quota_exceeded","message":"Out of requests","data":{"status":429}}"#, status: 429)
        }
        let g = await Fixtures.client(Fixtures.wpcom, stub).generateSEO(content: "Hi", postID: nil, wantTitle: true,
                                                                        wantDescription: true, language: nil)
        #expect(g == GeneratedSEO())
    }

    @Test func parsesReplies() {
        #expect(WordPressClient.parseSEOReply(#"{"titles":["  One  "]}"#, key: "titles") == "One")
        #expect(WordPressClient.parseSEOReply("```json\n{\"descriptions\":[\"Two\"]}\n```", key: "descriptions") == "Two")
        #expect(WordPressClient.parseSEOReply("not json", key: "titles") == nil)
        #expect(WordPressClient.parseSEOReply(#"{"titles":[]}"#, key: "titles") == nil)
    }

    @Test func onlyWhenPublishingWithBlankFields() {
        var caps = SiteCapabilities()
        caps.hasJetpackSEO = true
        var d = Draft()
        d.intent = .publish
        #expect(d.wantsGeneratedSEO(on: caps) == (true, true))
        d.seoTitle = "Mine"
        #expect(d.wantsGeneratedSEO(on: caps) == (false, true))
        d.intent = .schedule(Date().addingTimeInterval(3600))
        #expect(d.wantsGeneratedSEO(on: caps).description)
        d.intent = .draft
        #expect(d.wantsGeneratedSEO(on: caps) == (false, false))
        d.intent = .privatePost
        #expect(d.wantsGeneratedSEO(on: caps) == (false, false))
        d.intent = .publish
        caps.hasJetpackSEO = false
        #expect(d.wantsGeneratedSEO(on: caps) == (false, false))
    }

    @Test func sourceTextCoversTheLinkAndBody() {
        var d = Draft(format: .link)
        d.linkURL = URL(string: "https://example.com/story")
        d.linkPreview = LinkPreview(url: d.linkURL!, title: "The story", summary: "What happened")
        d.body = "My take.\n[gallery]\nMore."
        let text = d.seoSourceText
        #expect(text.contains("https://example.com/story") && text.contains("The story") && text.contains("What happened"))
        #expect(text.contains("My take.") && !text.contains("[gallery]"))
    }
}
