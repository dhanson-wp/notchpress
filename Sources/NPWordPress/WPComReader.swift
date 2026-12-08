import Foundation
import NPCore

/// Follows blogs in the WordPress.com Reader for the signed-in account.
///
/// A follow belongs to the account, not to a site, so this takes the account's bearer token
/// instead of a `Site`.
public struct WPComReader: Sendable {
    static let apiBase = "https://public-api.wordpress.com/rest/"
    /// Sent with each follow so WordPress.com can tell where it came from.
    static let source = "notchpress"

    private let token: String
    let session: URLSession

    public init(token: String, session: URLSession = .shared) {
        self.token = token
        self.session = session
    }

    /// A blog or feed the account now follows.
    public struct Follow: Sendable, Equatable {
        public var subscribed: Bool
        /// The followed site's WordPress.com blog id, when the reply has one.
        public var blogID: Int?
        public var feedID: Int?

        public init(subscribed: Bool, blogID: Int? = nil, feedID: Int? = nil) {
            self.subscribed = subscribed; self.blogID = blogID; self.feedID = feedID
        }
    }

    /// What happened to new-post emails for this follow.
    public enum Emails: Sendable, Equatable {
        /// Turned off.
        case off
        /// Asked for off, but it couldn't be done (no blog id, or the call failed).
        case unchanged
        /// Left alone on request, so the account's default applies.
        case accountDefault
    }

    /// A follow plus what happened to its emails.
    public struct Outcome: Sendable, Equatable {
        public var follow: Follow
        public var emails: Emails

        public init(follow: Follow, emails: Emails) {
            self.follow = follow; self.emails = emails
        }
    }

    // MARK: Calls

    /// `POST /rest/v1.1/read/following/mine/new`. Following a blog that's already followed succeeds.
    public func follow(url: URL) async throws -> Follow {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let body = try encoder.encode(["url": url.absoluteString, "source": Self.source])
        let json = try await send(path: "v1.1/read/following/mine/new", body: body)
        guard json["subscribed"]?.flexBool == true else {
            let said = (json["info"]?.flexString ?? json["message"]?.flexString).map(HTMLText.plain)?.nilIfEmpty
            let base = "WordPress.com couldn't follow that address. Check that it's a blog or a feed."
            throw WordPressError.site(code: "follow_failed",
                                      message: said.map { "\(base) (\($0))" } ?? base,
                                      status: 200)
        }
        let sub = json["subscription"]
        return Follow(subscribed: true,
                      blogID: Self.positiveID(sub, keys: ["blog_ID", "blog_id", "blogId"]),
                      feedID: Self.positiveID(sub, keys: ["feed_ID", "feed_id", "feedId"]))
    }

    /// `POST /rest/v1.2/read/site/{blogID}/post_email_subscriptions/delete`, which stops
    /// new-post emails for a blog the account follows. The follow stays.
    public func turnOffPostEmails(blogID: Int) async throws {
        let json = try await send(path: "v1.2/read/site/\(blogID)/post_email_subscriptions/delete", body: nil)
        // Success is `subscribed: false`. Anything else means the emails are still on.
        guard json["subscribed"]?.flexBool == false else {
            throw WordPressError.site(code: "post_emails_still_on",
                                      message: "WordPress.com didn't turn off new-post emails for that blog. You can turn them off in the Reader's subscription settings.",
                                      status: 200)
        }
    }

    /// Follows, then turns new-post emails off unless `emails` is true.
    ///
    /// Only the follow can throw. If the emails can't be turned off, the outcome says
    /// `.unchanged` instead, since the follow itself worked.
    public func follow(url: URL, emails: Bool) async throws -> Outcome {
        let follow = try await follow(url: url)
        if emails { return Outcome(follow: follow, emails: .accountDefault) }
        guard let blogID = follow.blogID else { return Outcome(follow: follow, emails: .unchanged) }
        do {
            try await turnOffPostEmails(blogID: blogID)
            return Outcome(follow: follow, emails: .off)
        } catch {
            return Outcome(follow: follow, emails: .unchanged)
        }
    }

    // MARK: Plumbing

    /// Reads a positive id from the first key present, as a number or a numeric string.
    ///
    /// GUESS: the field names inside `subscription` (`blog_ID`, `blog_id`, `blogId`, and the
    /// `feed_*` versions) aren't confirmed by a live call yet. Check them against a real reply.
    static func positiveID(_ object: JSONValue?, keys: [String]) -> Int? {
        for key in keys {
            if let id = object?[key]?.flexInt, id > 0 { return id }
        }
        return nil
    }

    private func send(path: String, body: Data?) async throws -> JSONValue {
        guard let url = URL(string: Self.apiBase + path) else {
            throw WordPressError.unexpectedResponse(detail: "an address that isn't valid")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            request.httpBody = body
            request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        }
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw WordPressClient.transportError(error)
        }
        guard let http = response as? HTTPURLResponse else {
            throw WordPressError.unexpectedResponse(detail: "not an HTTP response")
        }
        return try WordPressClient.decodeJSON(WordPressClient.check(data, http))
    }
}

extension WPComReader: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    // Keep the token out of logs, `print`, and `dump`.
    public var description: String { "WPComReader()" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [:]) }
}

extension WPComReader {
    /// Where to look for a WordPress.com sign-in, best first. The Reader belongs to an account, not
    /// to a site, so any site that was added through WordPress.com will do: the active one when it
    /// is one, then the others in order, then accounts that were signed in to without adding a site.
    /// Self-hosted sites have no account and are skipped. Empty means no WordPress.com account is
    /// connected.
    public static func credentialKeys(active: Site?, sites: [Site], accounts: [WPComAccountRecord] = []) -> [String] {
        var keys: [String] = []
        for site in [active].compactMap({ $0 }) + sites where site.kind == .wpcom && !keys.contains(site.credentialKey) {
            keys.append(site.credentialKey)
        }
        for account in accounts where !keys.contains(account.credentialKey) { keys.append(account.credentialKey) }
        return keys
    }
}
