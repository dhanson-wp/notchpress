import Foundation
import NPCore

/// Something went wrong talking to a WordPress site.
public enum WordPressError: Error, LocalizedError, Sendable, Equatable {
    /// The saved sign-in no longer works.
    case signedOut(message: String?)
    /// Signed in, but this account can't do that on this site.
    case notAllowed(message: String?)
    /// The post, term, or route doesn't exist on the site.
    case notFound(message: String?)
    /// The site answered with an error of its own.
    case site(code: String, message: String, status: Int)
    /// The site couldn't be reached at all.
    case unreachable(reason: String)
    /// The site answered, but not with anything NotchPress understands.
    case unexpectedResponse(detail: String)
    /// The site record is missing what's needed to call it (a blog id or a REST root).
    case misconfiguredSite(reason: String)
    /// A local file to upload couldn't be read.
    case unreadableFile(path: String)

    public var errorDescription: String? {
        switch self {
        case .signedOut(let message):
            return joined("You're signed out of this site. Sign in again in Settings to keep posting.", message)
        case .notAllowed(let message):
            return joined("Your account on this site isn't allowed to do that. Ask the site's admin for a role that can, such as Author or Editor.", message)
        case .notFound(let message):
            return joined("The site couldn't find that. It may have been deleted on the site.", message)
        case .site(_, let message, let status):
            let text = message.isEmpty ? "The site reported an error (\(status))." : "The site said: \(message)"
            return text + (status >= 500 ? " Try again in a minute; if it keeps happening, check the site's error log." : "")
        case .unreachable(let reason):
            return "NotchPress couldn't reach the site. Check your internet connection and the site address, then try again. (\(reason))"
        case .unexpectedResponse(let detail):
            return "The site sent back something NotchPress didn't expect. A security plugin or cache may be blocking the REST API. (\(detail))"
        case .misconfiguredSite(let reason):
            return "This site's settings in NotchPress are incomplete: \(reason). Remove the site and add it again."
        case .unreadableFile(let path):
            return "NotchPress couldn't read the file \(URL(fileURLWithPath: path).lastPathComponent). It may have been moved or deleted."
        }
    }

    /// The WordPress error code, when the site sent one.
    public var code: String? {
        if case .site(let code, _, _) = self { return code }
        return nil
    }

    private func joined(_ base: String, _ message: String?) -> String {
        guard let message, !message.isEmpty else { return base }
        return base + " The site said: \(message)"
    }
}

/// A WordPress error body: `{ "code": ..., "message": ..., "data": { "status": ... } }`.
struct APIErrorBody: Sendable {
    var code: String
    var message: String
    var status: Int
    var data: JSONValue?

    init?(data: Data, httpStatus: Int) {
        guard let json = try? JSONDecoder().decode(JSONValue.self, from: data), let obj = json.objectValue else { return nil }
        // WordPress.com v1.1 uses `error` and `message`.
        guard let code = obj["code"]?.flexString ?? obj["error"]?.flexString else { return nil }
        self.code = code
        self.message = HTMLText.plain(obj["message"]?.flexString ?? "")
        self.data = obj["data"]
        self.status = obj["data"]?["status"]?.flexInt ?? httpStatus
    }

    var wordPressError: WordPressError {
        let signedOutCodes: Set<String> = [
            "rest_not_logged_in", "invalid_token", "authorization_required", "incorrect_password",
            "invalid_username", "invalid_email", "application_passwords_disabled", "unauthorized",
        ]
        if status == 401 || signedOutCodes.contains(code) { return .signedOut(message: message.nilIfEmpty) }
        if status == 403 { return .notAllowed(message: message.nilIfEmpty) }
        if status == 404 { return .notFound(message: message.nilIfEmpty) }
        return .site(code: code, message: message, status: status)
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
