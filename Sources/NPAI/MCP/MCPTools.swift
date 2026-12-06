import Foundation
import NPCore

/// The result of one tool call before it's wrapped for the wire.
struct ToolOutcome: Sendable {
    var text: String
    var structured: JSONValue?
    var isError: Bool

    static func error(_ message: String) -> ToolOutcome { ToolOutcome(text: message, structured: nil, isError: true) }
    static func ok(_ structured: JSONValue) -> ToolOutcome {
        ToolOutcome(text: structured.compactString, structured: structured, isError: false)
    }
}

struct ToolInputError: Error { let message: String; init(_ m: String) { message = m } }

struct MCPToolDefinition: Sendable {
    let name: String
    let title: String
    let description: String
    let inputSchema: JSONValue
    let readOnly: Bool
    let destructive: Bool
}

// MARK: - Schemas

private func s(_ description: String, enum values: [String]? = nil, format: String? = nil, minLength: Int? = nil) -> JSONValue {
    obj(["type": "string", "description": .string(description), "enum": values.map(strs),
         "format": .from(format), "minLength": minLength.map { .number(Double($0)) }])
}
private func b(_ description: String) -> JSONValue { obj(["type": "boolean", "description": .string(description)]) }
private func list(_ description: String, maxItems: Int = 50) -> JSONValue {
    obj(["type": "array", "description": .string(description), "items": obj(["type": "string", "minLength": 1]),
         "maxItems": .number(Double(maxItems))])
}
private func object(_ props: [String: JSONValue], required: [String] = []) -> JSONValue {
    obj(["type": "object", "properties": .object(props), "required": required.isEmpty ? nil : strs(required),
         "additionalProperties": false])
}

enum MCPTools {
    static let siteField = s("The site to post to: its id, its name, or its host (such as example.com). From list_sites. Optional when only one site is set up.", minLength: 1)
    static let draftIDField = s("The draft's id, from create_draft or list_drafts.", format: "uuid")

    static func draftFields() -> [String: JSONValue] {
        [
            "site": siteField,
            "format": s("Post format. Use one the site supports (list_sites shows them). status and aside are short posts with no title; link shares link_url; quote is a quotation (in body) with quote_citation and optional after_quote text.",
                        enum: PostFormat.allCases.map(\.rawValue)),
            "title": s("Post title. Leave empty for status and aside posts."),
            "body": s("Post text in light Markdown: blank lines between paragraphs, **bold**, _italic_, `code`, [links](https://example.com), and lines starting with \"> \", \"- \" or \"# \". No HTML."),
            "link_url": s("For link posts, the URL being shared.", format: "uri"),
            "quote_citation": s("For quote posts, who said it, optionally with a source."),
            "after_quote": s("For quote posts, your own text after the quote and citation, in the same light Markdown as body."),
            "tags": list("Tag names. Existing tags are reused; new ones are created when the post is sent. Use search_terms to find existing tags.", maxItems: 30),
            "categories": list("Category names. Prefer existing categories (search_terms with taxonomy \"category\").", maxItems: 20),
            "terms": obj(["type": "object",
                          "description": "Terms for other taxonomies, keyed by taxonomy slug from list_sites, such as {\"place\": [\"Chicago\"]}.",
                          "additionalProperties": list("Term names for this taxonomy.")]),
            "excerpt": s("Optional short summary shown in feeds and search results."),
            "schedule_at": s("When to publish, as ISO 8601 with a time zone offset, such as 2026-12-24T09:00:00-06:00. Setting this makes the intent schedule.", format: "date-time"),
            "intent": s("What happens when the person approves the draft: publish it now, schedule it for schedule_at, save it on the site as a draft, or publish it privately. Defaults to publish. Nothing is sent until publish_draft is called and, usually, the person clicks Publish in the notch.",
                        enum: ["draft", "publish", "schedule", "private"]),
            "social_message": s("Custom text for the Jetpack Social share. Only for sites with Jetpack Social."),
            "share_to_social": b("Whether to share the post to the site's connected social accounts through Jetpack Social. Only for sites with Jetpack Social."),
            "email_subscribers": b("Whether to email the post to newsletter subscribers. Only for sites with a newsletter."),
            "newsletter_access": s("Who can read the post when the site has a newsletter.", enum: NewsletterAccess.allCases.map(\.rawValue)),
            "seo_title": s("Custom title for search engines."),
            "seo_description": s("Custom description for search engines, about 150 characters."),
        ]
    }

    static let definitions: [MCPToolDefinition] = {
        var update = draftFields()
        update["draft_id"] = draftIDField
        return [
            MCPToolDefinition(
                name: "list_sites", title: "List sites",
                description: "Lists the WordPress sites set up in NotchPress, with each site's id, name, URL, supported post formats, taxonomies, and whether it has Jetpack Social and a newsletter. Call this first to pick a site and see what it supports.",
                inputSchema: object([:]), readOnly: true, destructive: false),
            MCPToolDefinition(
                name: "list_drafts", title: "List drafts",
                description: "Lists drafts saved in NotchPress (not yet published), newest first, with their ids and titles.",
                inputSchema: object(["site": s("Only show drafts for this site (id, name, or host).", minLength: 1)]),
                readOnly: true, destructive: false),
            MCPToolDefinition(
                name: "get_draft", title: "Get draft",
                description: "Returns one draft in full: text, format, terms, media, schedule, and sharing options.",
                inputSchema: object(["draft_id": draftIDField], required: ["draft_id"]), readOnly: true, destructive: false),
            MCPToolDefinition(
                name: "create_draft", title: "Create draft",
                description: "Creates a new draft in NotchPress and shows it in the notch so the person can review it. This never publishes anything. Write the body in light Markdown. To publish afterward, call publish_draft.",
                inputSchema: object(draftFields()), readOnly: false, destructive: false),
            MCPToolDefinition(
                name: "update_draft", title: "Update draft",
                description: "Changes an existing draft. Only the fields you pass change; tags, categories, and terms you pass replace the old ones for that taxonomy. Pass an empty string to clear a text field.",
                inputSchema: object(update, required: ["draft_id"]), readOnly: false, destructive: false),
            MCPToolDefinition(
                name: "attach_media", title: "Attach media",
                description: "Adds an image, video, audio file, or document to a draft, from a file on this Mac (file_path) or a public URL (url). It's uploaded to the site when the post is sent. Give alt text for images.",
                inputSchema: object([
                    "draft_id": draftIDField,
                    "file_path": s("Absolute path to a file on this Mac, such as /Users/me/Pictures/photo.jpg.", minLength: 1),
                    "url": s("A public http or https URL to download the file from.", format: "uri"),
                    "alt": s("Alt text describing the image for people who can't see it."),
                    "caption": s("Optional caption shown under the media."),
                ], required: ["draft_id"]), readOnly: false, destructive: false),
            MCPToolDefinition(
                name: "search_terms", title: "Search terms",
                description: "Searches a site's existing tags, categories, or other taxonomy terms, so you can reuse them instead of inventing near-duplicates.",
                inputSchema: object([
                    "site": siteField,
                    "taxonomy": s("Taxonomy slug from list_sites, such as post_tag or category. Defaults to post_tag.", minLength: 1),
                    "query": s("Text to search for. Empty returns the most used terms."),
                ]), readOnly: true, destructive: false),
            MCPToolDefinition(
                name: "publish_draft", title: "Publish draft",
                description: "Asks NotchPress to send a draft to its site according to its intent (publish, schedule, private, or save as a site draft). Unless the person turned it off, NotchPress waits for them to click Publish in the notch, so the result may say it's waiting for approval; that's expected, so don't retry. Tell the person it's ready for their review.",
                inputSchema: object(["draft_id": draftIDField], required: ["draft_id"]), readOnly: false, destructive: true),
        ]
    }()

    static func definition(named name: String) -> MCPToolDefinition? { definitions.first { $0.name == name } }

    /// The tool list as sent on the wire, shaped for the protocol version in use.
    static func listJSON(version: String) -> JSONValue {
        let hasTitles = version >= "2025-06-18"
        let hasAnnotations = version >= "2025-03-26"
        return obj(["tools": arr(definitions.map { d in
            obj([
                "name": .string(d.name),
                "title": hasTitles ? .string(d.title) : nil,
                "description": .string(d.description),
                "inputSchema": d.inputSchema,
                "annotations": hasAnnotations ? obj([
                    "title": .string(d.title),
                    "readOnlyHint": .bool(d.readOnly),
                    "destructiveHint": .bool(d.destructive),
                    "idempotentHint": .bool(d.readOnly),
                    "openWorldHint": .bool(d.name == "publish_draft" || d.name == "attach_media"),
                ]) : nil,
            ])
        })])
    }
}

// MARK: - Running tools

struct MCPToolRunner: Sendable {
    let host: MCPToolHost

    func run(_ name: String, arguments: JSONValue) async -> ToolOutcome {
        guard let def = MCPTools.definition(named: name) else { return .error("Unknown tool \(name).") }
        let problems = SchemaValidator.validate(arguments, against: def.inputSchema)
        if !problems.isEmpty { return .error("Invalid arguments for \(name): " + problems.joined(separator: " ")) }
        let args = arguments.objectValue ?? [:]
        do {
            switch name {
            case "list_sites": return try await listSites()
            case "list_drafts": return try await listDrafts(args)
            case "get_draft": return try await getDraft(args)
            case "create_draft": return try await createDraft(args)
            case "update_draft": return try await updateDraft(args)
            case "attach_media": return try await attachMedia(args)
            case "search_terms": return try await searchTerms(args)
            case "publish_draft": return try await publish(args)
            default: return .error("Unknown tool \(name).")
            }
        } catch let e as ToolInputError {
            return .error(e.message)
        } catch {
            return .error((error as? LocalizedError)?.errorDescription ?? "NotchPress couldn't do that: \(error.localizedDescription)")
        }
    }

    // MARK: Tools

    private func listSites() async throws -> ToolOutcome {
        let sites = try await host.listSites()
        let note: JSONValue? = sites.isEmpty ? "No sites yet. Ask the person to add a site in NotchPress." : nil
        return .ok(obj(["sites": arr(sites.map(MCPJSON.site)), "note": note]))
    }

    private func listDrafts(_ args: [String: JSONValue]) async throws -> ToolOutcome {
        let sites = try await host.listSites()
        var drafts = try await host.listDrafts()
        if let siteArg = args["site"]?.stringValue {
            let site = try resolveSite(siteArg, in: sites)
            drafts = drafts.filter { $0.siteID == site.id }
        }
        drafts.sort { $0.updatedAt > $1.updatedAt }
        return .ok(obj(["drafts": arr(drafts.map { MCPJSON.draftSummary($0, sites: sites) })]))
    }

    private func getDraft(_ args: [String: JSONValue]) async throws -> ToolOutcome {
        let draft = try await existingDraft(args)
        let sites = try await host.listSites()
        return .ok(MCPJSON.draft(draft, sites: sites))
    }

    private func createDraft(_ args: [String: JSONValue]) async throws -> ToolOutcome {
        let sites = try await host.listSites()
        let site: Site
        if let siteArg = args["site"]?.stringValue {
            site = try resolveSite(siteArg, in: sites)
        } else if sites.count == 1 {
            site = sites[0]
        } else if sites.isEmpty {
            throw ToolInputError("There are no sites in NotchPress yet. Ask the person to add one, then try again.")
        } else {
            throw ToolInputError("Say which site to use with \"site\". The sites are: \(siteNames(sites)).")
        }
        var draft = Draft(siteID: site.id, format: .standard)
        draft.origin = "mcp"
        if args["format"] == nil, args["link_url"]?.stringValue != nil, site.capabilities.postFormats.contains(.link) {
            draft.format = .link
        }
        try apply(args, to: &draft, site: site, isNew: true)
        if draft.isEmpty { throw ToolInputError("The draft is empty. Give it a title, body, link_url, or quote.") }
        let saved = try await host.saveDraft(draft)
        var json = MCPJSON.draft(saved, sites: sites)
        if case .object(var o) = json {
            o["message"] = .string("Draft created and showing in the NotchPress notch. It hasn't been published. Call publish_draft when it's ready.")
            json = .object(o)
        }
        return .ok(json)
    }

    private func updateDraft(_ args: [String: JSONValue]) async throws -> ToolOutcome {
        var draft = try await existingDraft(args)
        let sites = try await host.listSites()
        var site = draft.siteID.flatMap { id in sites.first { $0.id == id } }
        if let siteArg = args["site"]?.stringValue {
            let newSite = try resolveSite(siteArg, in: sites)
            if newSite.id != draft.siteID { draft.siteID = newSite.id; draft.termIDs = [:] }
            site = newSite
        }
        try apply(args, to: &draft, site: site, isNew: false)
        draft.updatedAt = Date()
        if draft.sync == .synced { draft.sync = .modified }
        let saved = try await host.saveDraft(draft)
        var json = MCPJSON.draft(saved, sites: sites)
        if case .object(var o) = json { o["message"] = "Draft updated."; json = .object(o) }
        return .ok(json)
    }

    private func attachMedia(_ args: [String: JSONValue]) async throws -> ToolOutcome {
        let draft = try await existingDraft(args)
        let path = args["file_path"]?.stringValue
        let url = args["url"]?.stringValue
        let source: MCPMediaSource
        switch (path, url) {
        case (nil, nil): throw ToolInputError("Give either file_path (a file on this Mac) or url.")
        case (.some, .some): throw ToolInputError("Give file_path or url, not both.")
        case (let p?, nil):
            let expanded = (p as NSString).expandingTildeInPath
            guard expanded.hasPrefix("/") else { throw ToolInputError("file_path must be an absolute path, such as /Users/me/Pictures/photo.jpg.") }
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: expanded, isDirectory: &isDir) else {
                throw ToolInputError("There's no file at \(expanded).")
            }
            guard !isDir.boolValue else { throw ToolInputError("\(expanded) is a folder. Give the path to a file.") }
            source = .file(URL(fileURLWithPath: expanded))
        case (nil, let u?):
            source = .remote(URL(string: u)!) // format: uri already validated
        }
        let updated = try await host.attachMedia(
            draftID: draft.id, source: source,
            alt: args["alt"]?.stringValue, caption: args["caption"]?.stringValue)
        let sites = try await host.listSites()
        var json = MCPJSON.draft(updated, sites: sites)
        if case .object(var o) = json { o["message"] = "Media attached. It uploads when the post is sent."; json = .object(o) }
        return .ok(json)
    }

    private func searchTerms(_ args: [String: JSONValue]) async throws -> ToolOutcome {
        let sites = try await host.listSites()
        let site: Site
        if let siteArg = args["site"]?.stringValue { site = try resolveSite(siteArg, in: sites) }
        else if sites.count == 1 { site = sites[0] }
        else { throw ToolInputError("Say which site to search with \"site\". The sites are: \(siteNames(sites)).") }
        let taxonomy = try taxonomySlug(args["taxonomy"]?.stringValue ?? "post_tag", site: site)
        let query = args["query"]?.stringValue ?? ""
        let terms = try await host.searchTerms(siteID: site.id, taxonomy: taxonomy, query: query)
        return .ok(obj(["site_id": .string(site.id.uuidString), "taxonomy": .string(taxonomy), "terms": strs(terms)]))
    }

    private func publish(_ args: [String: JSONValue]) async throws -> ToolOutcome {
        let draft = try await existingDraft(args)
        guard draft.siteID != nil else { throw ToolInputError("This draft has no site yet. Set one with update_draft first.") }
        guard !draft.isEmpty else { throw ToolInputError("This draft is empty. Add text with update_draft first.") }
        if case .schedule(let date) = draft.intent, date <= Date() {
            throw ToolInputError("The scheduled time has passed. Set a future schedule_at with update_draft first.")
        }
        let outcome = try await host.requestPublish(draftID: draft.id)
        let id = JSONValue.string(draft.id.uuidString)
        switch outcome {
        case .waitingForApproval:
            return .ok(obj(["draft_id": id, "status": "waiting_for_approval",
                            "message": "The draft is waiting in the NotchPress notch for the person to review it and click Publish. It isn't live yet, and that's expected. Don't call publish_draft again; let the person know it's ready for their review."]))
        case .published(let url):
            let where_ = url.map { " It's live at \($0.absoluteString)." } ?? ""
            return .ok(obj(["draft_id": id, "status": "published", "url": .from(url), "message": .string("Published.\(where_)")]))
        case .scheduled(let date):
            let when = MCPDates.format(date)
            return .ok(obj(["draft_id": id, "status": "scheduled", "scheduled_at": .string(when),
                            "message": .string("Scheduled to publish at \(when).")]))
        case .savedAsDraft:
            return .ok(obj(["draft_id": id, "status": "saved_as_draft",
                            "message": "Saved to the site as a draft. It isn't public."]))
        }
    }

    // MARK: Helpers

    private func existingDraft(_ args: [String: JSONValue]) async throws -> Draft {
        guard let s = args["draft_id"]?.stringValue, let id = UUID(uuidString: s) else {
            throw ToolInputError("draft_id is required. Get it from create_draft or list_drafts.")
        }
        guard let draft = try await host.draft(id: id) else {
            throw ToolInputError("There's no draft with id \(s). It may have been published or deleted. Use list_drafts to see current drafts.")
        }
        return draft
    }

    func resolveSite(_ query: String, in sites: [Site]) throws -> Site {
        if sites.isEmpty { throw ToolInputError("There are no sites in NotchPress yet. Ask the person to add one.") }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = UUID(uuidString: q), let site = sites.first(where: { $0.id == id }) { return site }
        let byName = sites.filter { $0.name.compare(q, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
        if byName.count == 1 { return byName[0] }
        let host = Self.normalizedHost(q)
        let byHost = sites.filter { Self.normalizedHost($0.url.absoluteString) == host }
        if byHost.count == 1 { return byHost[0] }
        if byName.count > 1 || byHost.count > 1 {
            throw ToolInputError("More than one site matches \"\(q)\". Use the site id from list_sites.")
        }
        throw ToolInputError("No site matches \"\(q)\". The sites are: \(siteNames(sites)).")
    }

    static func normalizedHost(_ s: String) -> String {
        var t = s.lowercased().trimmingCharacters(in: .whitespaces)
        for p in ["https://", "http://"] where t.hasPrefix(p) { t.removeFirst(p.count) }
        if t.hasPrefix("www.") { t.removeFirst(4) }
        while t.hasSuffix("/") { t.removeLast() }
        return t
    }

    private func siteNames(_ sites: [Site]) -> String {
        sites.map { "\($0.name) (\($0.host), id \($0.id.uuidString))" }.joined(separator: "; ")
    }

    func taxonomySlug(_ raw: String, site: Site?) throws -> String {
        let aliases = ["tags": "post_tag", "tag": "post_tag", "categories": "category", "categories_": "category"]
        let slug = aliases[raw.lowercased()] ?? raw
        guard let site, !site.capabilities.taxonomies.isEmpty else { return slug }
        if let t = site.capabilities.taxonomies.first(where: { $0.slug == slug || $0.restBase == slug }) { return t.slug }
        let known = site.capabilities.taxonomies.map(\.slug).joined(separator: ", ")
        throw ToolInputError("The site has no taxonomy \"\(raw)\". It has: \(known).")
    }

    /// Copies validated arguments onto a draft, checking them against what the site supports.
    func apply(_ args: [String: JSONValue], to draft: inout Draft, site: Site?, isNew: Bool) throws {
        let caps = site?.capabilities
        func str(_ key: String) -> String? { args[key]?.stringValue }

        if let f = str("format"), let format = PostFormat(rawValue: f) {
            if let caps, format != .standard, !caps.postFormats.contains(format) {
                let supported = caps.postFormats.map(\.rawValue).joined(separator: ", ")
                throw ToolInputError("This site doesn't support the \(f) format. It supports: \(supported).")
            }
            draft.format = format
        }
        if let v = str("title") { draft.title = v }
        if let v = str("body") { draft.body = v }
        if let v = str("excerpt") { draft.excerpt = v }
        if let v = str("quote_citation") { draft.quoteCitation = v }
        if let v = str("after_quote") { draft.afterQuote = v }
        if let v = str("seo_title") { draft.seoTitle = v }
        if let v = str("seo_description") { draft.seoDescription = v }
        if let v = str("link_url") {
            let url = URL(string: v)
            if url != draft.linkURL { draft.linkPreview = nil }
            draft.linkURL = url
        }
        if draft.format == .link, draft.linkURL == nil {
            throw ToolInputError("Link posts need link_url.")
        }

        func setTerms(_ taxonomy: String, _ names: [String]) {
            let cleaned = names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            draft.termNames[taxonomy] = cleaned.isEmpty ? nil : cleaned
            draft.termIDs[taxonomy] = nil
        }
        if let tags = args["tags"]?.arrayValue { setTerms(try taxonomySlug("post_tag", site: site), tags.compactMap(\.stringValue)) }
        if let cats = args["categories"]?.arrayValue { setTerms(try taxonomySlug("category", site: site), cats.compactMap(\.stringValue)) }
        if let terms = args["terms"]?.objectValue {
            for (tax, names) in terms.sorted(by: { $0.key < $1.key }) {
                setTerms(try taxonomySlug(tax, site: site), names.arrayValue?.compactMap(\.stringValue) ?? [])
            }
        }

        let scheduleDate = str("schedule_at").flatMap(MCPDates.parse)
        if let scheduleDate, scheduleDate <= Date() {
            throw ToolInputError("schedule_at is in the past. Give a future time, or use intent \"publish\".")
        }
        switch str("intent") {
        case "draft": draft.intent = .draft
        case "publish": draft.intent = .publish
        case "private": draft.intent = .privatePost
        case "schedule":
            if let scheduleDate { draft.intent = .schedule(scheduleDate) }
            else if case .schedule = draft.intent {}
            else { throw ToolInputError("intent \"schedule\" needs schedule_at.") }
        default:
            if let scheduleDate { draft.intent = .schedule(scheduleDate) }
        }

        if let share = args["share_to_social"]?.boolValue {
            if share, let caps, !caps.hasJetpackSocial {
                throw ToolInputError("This site doesn't have Jetpack Social, so it can't share to social accounts.")
            }
            draft.social.enabled = share
        } else if isNew, let caps, !caps.hasJetpackSocial {
            draft.social.enabled = false
        }
        if let m = str("social_message") {
            if !m.isEmpty, let caps, !caps.hasJetpackSocial {
                throw ToolInputError("This site doesn't have Jetpack Social, so social_message can't be used.")
            }
            draft.social.message = m
        }
        if let send = args["email_subscribers"]?.boolValue {
            if send, let caps, !caps.hasNewsletter {
                throw ToolInputError("This site doesn't have a newsletter, so it can't email subscribers.")
            }
            draft.newsletter.sendEmail = send
        } else if isNew, let caps, !caps.hasNewsletter {
            draft.newsletter.sendEmail = false
        }
        if let a = str("newsletter_access"), let access = NewsletterAccess(rawValue: a) {
            if let caps, !caps.hasNewsletter, access != .everybody {
                throw ToolInputError("This site doesn't have a newsletter, so newsletter_access can't be used.")
            }
            draft.newsletter.access = access
        }
    }
}

// MARK: - Output shapes

enum MCPJSON {
    static func site(_ s: Site) -> JSONValue {
        let c = s.capabilities
        return obj([
            "id": .string(s.id.uuidString),
            "name": .string(s.name),
            "url": .string(s.url.absoluteString),
            "host": .string(s.host),
            "formats": strs(c.postFormats.map(\.rawValue)),
            "taxonomies": arr(c.taxonomies.map { t in
                obj(["slug": .string(t.slug), "name": .string(t.name), "hierarchical": .bool(t.hierarchical)])
            }),
            "jetpack_social": .bool(c.hasJetpackSocial),
            "social_connections": arr(c.socialConnections.map { obj(["service": .string($0.service), "name": .string($0.displayName)]) }),
            "newsletter": .bool(c.hasNewsletter),
            "can_publish": .bool(c.canPublish),
            "time_zone": .string(c.timeZone.identifier),
        ])
    }

    static func intentName(_ i: PublishIntent) -> String {
        switch i {
        case .draft: "draft"
        case .publish: "publish"
        case .schedule: "schedule"
        case .privatePost: "private"
        }
    }

    static func syncName(_ s: Draft.SyncState) -> String {
        switch s {
        case .local: "local"
        case .synced: "synced"
        case .modified: "modified"
        case .queued: "queued"
        }
    }

    static func draftSummary(_ d: Draft, sites: [Site]) -> JSONValue {
        let site = d.siteID.flatMap { id in sites.first { $0.id == id } }
        return obj([
            "id": .string(d.id.uuidString),
            "title": .string(d.displayTitle),
            "format": .string(d.format.rawValue),
            "site_id": .from(d.siteID?.uuidString),
            "site_name": .from(site?.name),
            "intent": .string(intentName(d.intent)),
            "updated_at": .string(MCPDates.format(d.updatedAt)),
        ])
    }

    static func draft(_ d: Draft, sites: [Site]) -> JSONValue {
        let site = d.siteID.flatMap { id in sites.first { $0.id == id } }
        var terms: [String: JSONValue] = [:]
        for (tax, names) in d.termNames where !names.isEmpty { terms[tax] = strs(names) }
        var scheduled: JSONValue?
        if case .schedule(let date) = d.intent { scheduled = .string(MCPDates.format(date, in: site?.capabilities.timeZone ?? .current)) }
        return obj([
            "id": .string(d.id.uuidString),
            "site_id": .from(d.siteID?.uuidString),
            "site_name": .from(site?.name),
            "format": .string(d.format.rawValue),
            "title": .string(d.title),
            "body": .string(d.body),
            "link_url": .from(d.linkURL),
            "quote_citation": d.quoteCitation.isEmpty ? nil : .string(d.quoteCitation),
            "after_quote": d.afterQuote.isEmpty ? nil : .string(d.afterQuote),
            "excerpt": d.excerpt.isEmpty ? nil : .string(d.excerpt),
            "terms": .object(terms),
            "existing_term_ids": d.termIDs.isEmpty ? nil : .object(d.termIDs.mapValues { .array($0.map { .number(Double($0)) }) }),
            "intent": .string(intentName(d.intent)),
            "schedule_at": scheduled,
            "media": arr(d.media.map { m in
                obj(["id": .string(m.id.uuidString), "kind": .string(m.kind.rawValue), "filename": .string(m.filename),
                     "alt": .string(m.alt), "caption": .string(m.caption), "uploaded": .bool(m.isUploaded)])
            }),
            "share_to_social": .bool(d.social.enabled),
            "social_message": d.social.message.isEmpty ? nil : .string(d.social.message),
            "email_subscribers": .bool(d.newsletter.sendEmail),
            "newsletter_access": .string(d.newsletter.access.rawValue),
            "seo_title": d.seoTitle.isEmpty ? nil : .string(d.seoTitle),
            "seo_description": d.seoDescription.isEmpty ? nil : .string(d.seoDescription),
            "remote_link": .from(d.remoteLink),
            "sync": .string(syncName(d.sync)),
            "updated_at": .string(MCPDates.format(d.updatedAt)),
        ])
    }
}
