import Foundation
import Testing
@testable import NPAI
import NPCore

private let modernMeta = #""_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{},"io.modelcontextprotocol/clientInfo":{"name":"test","version":"1"}}"#

struct MCPHarness {
    let host: FakeHost
    let server: MCPServer
    let site: Site

    init(sites: [Site]? = nil) {
        let s = sites ?? [Fixtures.site()]
        site = s.first ?? Fixtures.site()
        host = FakeHost(sites: s)
        server = MCPServer(host: host, version: "1.2.3")
    }

    func send(_ json: String) async -> JSONValue? {
        await server.handle(Data(json.utf8)).flatMap(JSONValue.decode)
    }

    /// A legacy-style tools/call (after initialize). Returns the result object.
    func call(_ tool: String, _ args: String = "{}", id: Int = 9) async -> JSONValue {
        let reply = await send(#"{"jsonrpc":"2.0","id":\#(id),"method":"tools/call","params":{"name":"\#(tool)","arguments":\#(args)}}"#)
        return reply?["result"] ?? .null
    }

    func modernCall(_ tool: String, _ args: String = "{}") async -> JSONValue? {
        await send(#"{"jsonrpc":"2.0","id":"m1","method":"tools/call","params":{"name":"\#(tool)","arguments":\#(args),\#(modernMeta)}}"#)
    }
}

extension JSONValue {
    var text: String { self["content"]?.arrayValue?.first?["text"]?.stringValue ?? "" }
    var isError: Bool { self["isError"]?.boolValue ?? false }
}

@Suite struct MCPLegacyFlowTests {
    @Test func initializeListCall() async throws {
        let h = MCPHarness()
        let initReply = try #require(await h.send(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"Claude","version":"1"}}}"#))
        #expect(initReply["id"] == 1)
        let result = try #require(initReply["result"])
        #expect(result["protocolVersion"] == "2025-06-18")
        #expect(result["serverInfo"]?["name"] == "NotchPress")
        #expect(result["serverInfo"]?["version"] == "1.2.3")
        #expect(result["capabilities"]?["tools"] != nil)
        #expect(result["instructions"]?.stringValue?.contains("list_sites") == true)

        #expect(await h.send(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)

        let list = try #require(await h.send(#"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#))
        let tools = try #require(list["result"]?["tools"]?.arrayValue)
        let names = tools.compactMap { $0["name"]?.stringValue }
        #expect(names == ["list_sites", "list_drafts", "get_draft", "create_draft", "update_draft", "attach_media", "search_terms", "publish_draft"])
        for tool in tools {
            #expect(tool["inputSchema"]?["type"] == "object")
            #expect(tool["inputSchema"]?["additionalProperties"] == false)
            #expect((tool["description"]?.stringValue?.count ?? 0) > 40)
            #expect(tool["title"] != nil)
        }
        #expect(list["result"]?["resultType"] == nil) // legacy results don't carry resultType

        let sites = await h.call("list_sites")
        #expect(!sites.isError)
        let structured = try #require(sites["structuredContent"]?["sites"]?.arrayValue?.first)
        #expect(structured["name"] == "Derek's Blog")
        #expect(structured["host"] == "example.com")
        #expect(structured["jetpack_social"] == true)
        #expect(structured["newsletter"] == true)
        #expect(structured["formats"]?.arrayValue?.contains("link") == true)
        // Text content mirrors the structured JSON.
        #expect(JSONValue.decode(Data(sites.text.utf8)) == sites["structuredContent"])
    }

    @Test func unknownVersionNegotiatesLatestLegacy() async throws {
        let h = MCPHarness()
        let reply = await h.send(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2099-01-01","capabilities":{}}}"#)
        #expect(reply?["result"]?["protocolVersion"] == "2025-11-25")
    }

    @Test func oldVersionHasNoStructuredContentOrTitles() async throws {
        let h = MCPHarness()
        _ = await h.send(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{}}}"#)
        let list = await h.send(#"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#)
        #expect(list?["result"]?["tools"]?.arrayValue?.first?["title"] == nil)
        let r = await h.call("list_sites")
        #expect(r["structuredContent"] == nil)
        #expect(r.text.contains("Derek's Blog"))
    }

    @Test func batchesOnlyIn20250326() async throws {
        let h = MCPHarness()
        _ = await h.send(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{}}}"#)
        let rejected = await h.send(#"[{"jsonrpc":"2.0","id":2,"method":"ping"}]"#)
        #expect(rejected?["error"]?["code"] == -32600)

        _ = await h.send(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{}}}"#)
        let batch = try #require(await h.send(#"[{"jsonrpc":"2.0","id":2,"method":"ping"},{"jsonrpc":"2.0","method":"notifications/initialized"},{"jsonrpc":"2.0","id":3,"method":"tools/list"}]"#)?.arrayValue)
        #expect(batch.count == 2)
        #expect(batch[0]["id"] == 2)
        #expect(batch[1]["result"]?["tools"] != nil)
    }

    @Test func protocolErrors() async throws {
        let h = MCPHarness()
        #expect(await h.send("{not json")?["error"]?["code"] == -32700)
        #expect(await h.send(#"{"jsonrpc":"2.0","id":1,"method":"resources/list"}"#)?["error"]?["code"] == -32601)
        #expect(await h.send(#"{"jsonrpc":"1.0","id":1,"method":"ping"}"#)?["error"]?["code"] == -32600)
        #expect(await h.send(#"{"jsonrpc":"2.0","id":null,"method":"ping"}"#)?["error"]?["code"] == -32600)
        #expect(await h.send(#"[]"#)?["error"]?["code"] == -32600)
        let unknownTool = await h.send(#"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"delete_everything","arguments":{}}}"#)
        #expect(unknownTool?["error"]?["code"] == -32602)
        #expect(unknownTool?["id"] == 5)
        #expect(await h.send(#"{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{}}"#)?["error"]?["code"] == -32602)
        // Pings and responses from the client.
        #expect(await h.send(#"{"jsonrpc":"2.0","id":"p","method":"ping"}"#)?["result"] == .object([:]))
        #expect(await h.send(#"{"jsonrpc":"2.0","id":7,"result":{}}"#) == nil)
        #expect(await h.send(#"{"jsonrpc":"2.0","method":"notifications/cancelled","params":{"requestId":1}}"#) == nil)
    }
}

@Suite struct MCPModernFlowTests {
    @Test func discoverListCall() async throws {
        let h = MCPHarness()
        let discover = try #require(await h.send(#"{"jsonrpc":"2.0","id":"d","method":"server/discover","params":{\#(modernMeta)}}"#)?["result"])
        #expect(discover["resultType"] == "complete")
        #expect(discover["supportedVersions"]?.arrayValue?.first == "2026-07-28")
        #expect(discover["supportedVersions"]?.arrayValue?.contains("2025-06-18") == true)
        #expect(discover["capabilities"]?["tools"] != nil)
        #expect(discover["_meta"]?["io.modelcontextprotocol/serverInfo"]?["name"] == "NotchPress")

        let list = try #require(await h.send(#"{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{\#(modernMeta)}}"#)?["result"])
        #expect(list["resultType"] == "complete")
        #expect(list["tools"]?.arrayValue?.count == 8)

        let created = try #require(await h.modernCall("create_draft", #"{"title":"Hello","body":"First **post**.","tags":["swift"]}"#)?["result"])
        #expect(created["resultType"] == "complete")
        #expect(!created.isError)
        #expect(created["structuredContent"]?["title"] == "Hello")
        #expect(created["structuredContent"]?["message"]?.stringValue?.contains("hasn't been published") == true)
    }

    @Test func missingCapabilitiesIsInvalidParams() async {
        let h = MCPHarness()
        let r = await h.send(#"{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28"}}}"#)
        #expect(r?["error"]?["code"] == -32602)
    }

    @Test func unsupportedVersion() async {
        let h = MCPHarness()
        let r = await h.send(#"{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"1900-01-01","io.modelcontextprotocol/clientCapabilities":{}}}}"#)
        #expect(r?["error"]?["code"] == -32022)
        #expect(r?["error"]?["data"]?["requested"] == "1900-01-01")
        #expect(r?["error"]?["data"]?["supported"]?.arrayValue?.contains("2026-07-28") == true)
    }

    @Test func unknownModernMethod() async {
        let h = MCPHarness()
        let r = await h.send(#"{"jsonrpc":"2.0","id":1,"method":"prompts/list","params":{\#(modernMeta)}}"#)
        #expect(r?["error"]?["code"] == -32601)
    }

    @Test func httpStatusMapping() async throws {
        let h = MCPHarness()
        func post(_ body: String, _ headers: [String: String]) async -> MCPHTTPReply {
            await h.server.handleHTTP(body: Data(body.utf8), headers: headers)
        }
        let good = ["MCP-Protocol-Version": "2026-07-28", "Mcp-Method": "tools/call", "Mcp-Name": "list_sites"]
        let ok = await post(#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"list_sites","arguments":{},\#(modernMeta)}}"#, good)
        #expect(ok.status == 200)

        var mismatch = good; mismatch["Mcp-Name"] = "get_draft"
        let bad = await post(#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"list_sites","arguments":{},\#(modernMeta)}}"#, mismatch)
        #expect(bad.status == 400)
        #expect(JSONValue.decode(bad.body!)?["error"]?["code"] == -32020)

        var encoded = good; encoded["Mcp-Name"] = "=?base64?\(Data("list_sites".utf8).base64EncodedString())?="
        #expect(await post(#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"list_sites","arguments":{},\#(modernMeta)}}"#, encoded).status == 200)

        let notFound = await post(#"{"jsonrpc":"2.0","id":1,"method":"prompts/list","params":{\#(modernMeta)}}"#,
                                  ["MCP-Protocol-Version": "2026-07-28", "Mcp-Method": "prompts/list"])
        #expect(notFound.status == 404)

        let unsupported = await post(#"{"jsonrpc":"2.0","id":1,"method":"ping"}"#, ["MCP-Protocol-Version": "1999-01-01"])
        #expect(unsupported.status == 400)
        #expect(JSONValue.decode(unsupported.body!)?["error"]?["code"] == -32022)

        let note = await post(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#, [:])
        #expect(note.status == 202)
        #expect(note.body == nil)

        let legacy = await post(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{}}}"#, [:])
        #expect(legacy.status == 200)

        #expect(await post("nope", [:]).status == 400)
    }
}

@Suite struct MCPToolTests {
    @Test func createDraftMapsEveryField() async throws {
        let h = MCPHarness()
        let future = MCPDates.format(Date().addingTimeInterval(86_400))
        let r = await h.call("create_draft", #"""
        {"site":"example.com","format":"link","title":"Worth reading","body":"Great **post**.","link_url":"https://swift.org/blog",
         "tags":["swift"," "],"categories":["Links"],"terms":{"place":["Chicago"]},"excerpt":"Short","schedule_at":"\#(future)",
         "social_message":"New post!","share_to_social":true,"email_subscribers":false,"newsletter_access":"subscribers",
         "seo_title":"SEO","seo_description":"Desc"}
        """#)
        #expect(!r.isError, "\(r.text)")
        let drafts = try await h.host.listDrafts()
        let d = try #require(drafts.first)
        #expect(d.siteID == h.site.id)
        #expect(d.origin == "mcp")
        #expect(d.format == .link)
        #expect(d.linkURL?.absoluteString == "https://swift.org/blog")
        #expect(d.termNames["post_tag"] == ["swift"])
        #expect(d.termNames["category"] == ["Links"])
        #expect(d.termNames["place"] == ["Chicago"])
        guard case .schedule = d.intent else { Issue.record("expected schedule"); return }
        #expect(d.social.enabled)
        #expect(d.social.message == "New post!")
        #expect(!d.newsletter.sendEmail)
        #expect(d.newsletter.access == .subscribers)
        #expect(d.seoTitle == "SEO")
        #expect(r["structuredContent"]?["intent"] == "schedule")
    }

    @Test(arguments: [
        (#"{"title":"x","format":"video"}"#, "doesn't support the video format"),
        (#"{"title":"x","colour":"red"}"#, "Unknown field \"colour\""),
        (#"{"title":5}"#, "\"title\" should be a string"),
        (#"{"title":"x","intent":"yolo"}"#, "must be one of: draft, publish, schedule, private"),
        (#"{"title":"x","link_url":"not a url"}"#, "full http or https URL"),
        (#"{"title":"x","schedule_at":"tomorrow"}"#, "ISO 8601"),
        (#"{"title":"x","schedule_at":"2001-01-01T00:00:00Z"}"#, "in the past"),
        (#"{"title":"x","intent":"schedule"}"#, "needs schedule_at"),
        (#"{"title":"x","tags":"swift"}"#, "\"tags\" should be an array"),
        (#"{"title":"x","terms":{"genre":["a"]}}"#, "no taxonomy \"genre\""),
        (#"{"format":"link","title":"x"}"#, "Link posts need link_url"),
        (#"{"body":""}"#, "The draft is empty"),
        (#"{"title":"x","site":"nowhere.net"}"#, "No site matches"),
    ])
    func createDraftValidation(args: String, expected: String) async {
        let h = MCPHarness()
        let r = await h.call("create_draft", args)
        #expect(r.isError)
        #expect(r.text.contains(expected), "\(r.text)")
        #expect(r["structuredContent"] == nil)
    }

    @Test func featureChecksAgainstSite() async {
        let h = MCPHarness(sites: [Fixtures.site(social: false, newsletter: false)])
        let social = await h.call("create_draft", #"{"title":"x","share_to_social":true}"#)
        #expect(social.isError && social.text.contains("Jetpack Social"))
        let news = await h.call("create_draft", #"{"title":"x","email_subscribers":true}"#)
        #expect(news.isError && news.text.contains("newsletter"))
        let fine = await h.call("create_draft", #"{"title":"x"}"#)
        #expect(!fine.isError)
        #expect(fine["structuredContent"]?["share_to_social"] == false)
    }

    @Test func siteResolution() async {
        let a = Fixtures.site(name: "Blog", url: "https://www.blog.example")
        let b = Fixtures.site(name: "Photos", url: "https://photos.example/")
        let h = MCPHarness(sites: [a, b])
        let needsSite = await h.call("create_draft", #"{"title":"x"}"#)
        #expect(needsSite.isError && needsSite.text.contains("Say which site"))
        for query in ["photos", "photos.example", "https://photos.example", b.id.uuidString] {
            let r = await h.call("create_draft", #"{"title":"x","site":"\#(query)"}"#)
            #expect(r["structuredContent"]?["site_id"] == .string(b.id.uuidString), "\(query)")
        }
        let byHost = await h.call("create_draft", #"{"title":"x","site":"blog.example"}"#)
        #expect(byHost["structuredContent"]?["site_name"] == "Blog")
    }

    @Test func updateDraftIsPartial() async throws {
        let h = MCPHarness()
        let created = await h.call("create_draft", #"{"title":"One","body":"Body","tags":["a","b"]}"#)
        let id = try #require(created["structuredContent"]?["id"]?.stringValue)
        let updated = await h.call("update_draft", #"{"draft_id":"\#(id)","title":"Two","tags":["c"],"excerpt":""}"#)
        #expect(!updated.isError, "\(updated.text)")
        let d = try #require(try await h.host.draft(id: UUID(uuidString: id)!))
        #expect(d.title == "Two")
        #expect(d.body == "Body")
        #expect(d.termNames["post_tag"] == ["c"])

        let missing = await h.call("update_draft", #"{"title":"x"}"#)
        #expect(missing.isError && missing.text.contains("draft_id"))
        let unknown = await h.call("update_draft", #"{"draft_id":"\#(UUID().uuidString)","title":"x"}"#)
        #expect(unknown.isError && unknown.text.contains("no draft"))
        let badID = await h.call("get_draft", #"{"draft_id":"123"}"#)
        #expect(badID.isError)
    }

    @Test func listAndGetDrafts() async throws {
        let h = MCPHarness()
        let created = await h.call("create_draft", #"{"title":"Listed","body":"b"}"#)
        let id = try #require(created["structuredContent"]?["id"]?.stringValue)
        let list = await h.call("list_drafts")
        #expect(list["structuredContent"]?["drafts"]?.arrayValue?.first?["title"] == "Listed")
        let got = await h.call("get_draft", #"{"draft_id":"\#(id)"}"#)
        #expect(got["structuredContent"]?["body"] == "b")
    }

    @Test func attachMedia() async throws {
        let h = MCPHarness()
        let id = try #require(await h.call("create_draft", #"{"title":"Pics"}"#)["structuredContent"]?["id"]?.stringValue)
        let file = FileManager.default.temporaryDirectory.appending(path: "np-\(UUID().uuidString).jpg")
        try Data([0xFF, 0xD8]).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        let local = await h.call("attach_media", #"{"draft_id":"\#(id)","file_path":"\#(file.path)","alt":"A dog"}"#)
        #expect(!local.isError, "\(local.text)")
        #expect(local["structuredContent"]?["media"]?.arrayValue?.first?["alt"] == "A dog")
        let remote = await h.call("attach_media", #"{"draft_id":"\#(id)","url":"https://example.com/a.png","caption":"Cap"}"#)
        #expect(!remote.isError)
        let media = await h.host.media
        #expect(media.count == 2)
        if case .file(let u) = media[0].1 { #expect(u.path == file.path) } else { Issue.record("expected a file source") }
        #expect(media[1].1 == .remote(URL(string: "https://example.com/a.png")!))

        #expect(await h.call("attach_media", #"{"draft_id":"\#(id)"}"#).text.contains("Give either"))
        #expect(await h.call("attach_media", #"{"draft_id":"\#(id)","file_path":"relative/x.jpg"}"#).text.contains("absolute"))
        #expect(await h.call("attach_media", #"{"draft_id":"\#(id)","file_path":"/nope/missing.jpg"}"#).text.contains("no file"))
        #expect(await h.call("attach_media", #"{"draft_id":"\#(id)","file_path":"/a","url":"https://x.com/a"}"#).text.contains("not both"))
    }

    @Test func searchTerms() async {
        let h = MCPHarness()
        let r = await h.call("search_terms", #"{"taxonomy":"tags","query":"swift"}"#)
        #expect(r["structuredContent"]?["taxonomy"] == "post_tag")
        #expect(r["structuredContent"]?["terms"] == .array(["swift", "swiftui"]))
    }

    @Test func publishOutcomes() async throws {
        let h = MCPHarness()
        let id = try #require(await h.call("create_draft", #"{"title":"Ship it"}"#)["structuredContent"]?["id"]?.stringValue)

        let waiting = await h.call("publish_draft", #"{"draft_id":"\#(id)"}"#)
        #expect(waiting["structuredContent"]?["status"] == "waiting_for_approval")
        #expect(waiting.text.contains("click Publish"))

        await h.host.setOutcome(.published(URL(string: "https://example.com/ship-it")))
        let live = await h.call("publish_draft", #"{"draft_id":"\#(id)"}"#)
        #expect(live["structuredContent"]?["url"] == "https://example.com/ship-it")

        await h.host.setOutcome(.scheduled(Date(timeIntervalSince1970: 2_000_000_000)))
        #expect(await h.call("publish_draft", #"{"draft_id":"\#(id)"}"#)["structuredContent"]?["status"] == "scheduled")
        await h.host.setOutcome(.savedAsDraft)
        #expect(await h.call("publish_draft", #"{"draft_id":"\#(id)"}"#)["structuredContent"]?["status"] == "saved_as_draft")
        #expect(await h.host.published.count == 4)
    }

    @Test func hostErrorsBecomeToolErrors() async {
        let server = MCPServer(host: OfflineToolHost(), version: "1")
        let reply = await server.handle(Data(#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"list_sites","arguments":{}}}"#.utf8))
        let result = JSONValue.decode(reply!)?["result"]
        #expect(result?.isError == true)
        #expect(result?.text.contains("Open NotchPress first") == true)
    }

    @Test func noSites() async {
        let h = MCPHarness(sites: [])
        let r = await h.call("create_draft", #"{"title":"x"}"#)
        #expect(r.isError && r.text.contains("no sites"))
        let list = await h.call("list_sites")
        #expect(list["structuredContent"]?["note"] != nil)
    }
}
