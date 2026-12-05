import Foundation

/// Everything that can go wrong while signing in, worded for the person using the app.
///
/// No case ever carries a token, password, or authorization code.
public enum AuthError: Error, LocalizedError, Sendable, Equatable {
    /// Why Application Passwords can't be used on a site.
    public enum PasswordsUnavailableReason: String, Sendable, Equatable {
        /// The site isn't served over HTTPS, so WordPress turns the feature off.
        case noHTTPS
        /// The site or a security plugin has turned the feature off.
        case disabled
    }

    /// This build has no WordPress.com app details (client id, plus a secret or a broker).
    case wpcomNotConfigured
    /// The person backed out of signing in.
    case cancelled
    /// The callback didn't come from the sign-in this app started.
    case stateMismatch
    /// The callback URL was missing the parts we need.
    case invalidCallback
    /// WordPress.com sent back an OAuth error other than a cancel.
    case oauthError(code: String)
    /// Trading the sign-in code for a token failed.
    case tokenExchangeFailed(code: String?)
    /// What the person typed doesn't look like a web address.
    case invalidAddress
    /// The site couldn't be reached at all.
    case cantReach(host: String)
    /// The site answered, but it isn't WordPress.
    case notWordPress
    /// It's WordPress, but its REST API is turned off or blocked.
    case restAPIUnavailable
    /// It's WordPress, but Application Passwords can't be used.
    case applicationPasswordsUnavailable(PasswordsUnavailableReason)
    /// Refused to send a password over plain http to a non-local host.
    case insecureConnection(host: String)
    /// The username or Application Password is wrong, or was revoked.
    case invalidCredentials
    /// The server dropped the Authorization header before WordPress saw it.
    case authorizationHeaderStripped
    /// The account signed in fine but can't write posts.
    case notAllowedToPost
    /// The server answered with an unexpected HTTP status.
    case server(status: Int)
    /// The server answered with something we couldn't read.
    case unexpectedResponse
    /// Waited too long.
    case timedOut
    /// A Keychain call failed.
    case keychain(status: Int32)

    public var errorDescription: String? {
        switch self {
        case .wpcomNotConfigured:
            "WordPress.com sign-in isn't set up in this copy of NotchPress. If you built it yourself, register an app at developer.wordpress.com/apps and add its details to the build settings."
        case .cancelled:
            "Sign-in was cancelled. Nothing was changed; you can try again any time."
        case .stateMismatch:
            "That sign-in response didn't match the request NotchPress sent, so it was ignored. Please start signing in again."
        case .invalidCallback:
            "The sign-in response was incomplete. Please start signing in again."
        case .oauthError(let code):
            "WordPress.com couldn't finish signing you in (\(code)). Please try again."
        case .tokenExchangeFailed(let code):
            if let code {
                "WordPress.com didn't accept the sign-in (\(code)). Please start signing in again."
            } else {
                "WordPress.com didn't accept the sign-in. Please start signing in again."
            }
        case .invalidAddress:
            "That doesn't look like a web address. Try something like example.com."
        case .cantReach(let host):
            "Couldn't reach \(host). Check the address and your internet connection, then try again."
        case .notWordPress:
            "That site doesn't look like WordPress. Check the address, or try the address of the WordPress install itself."
        case .restAPIUnavailable:
            "This WordPress site has its REST API turned off or blocked, often by a security plugin or firewall. Ask whoever runs the site to allow it."
        case .applicationPasswordsUnavailable(.noHTTPS):
            "Application Passwords need the site to use HTTPS. Turn on HTTPS for the site, then try again."
        case .applicationPasswordsUnavailable(.disabled):
            "Application Passwords are turned off on this site, often by a security plugin. Turn them back on under Users, or ask whoever runs the site."
        case .insecureConnection(let host):
            "NotchPress won't send your password to \(host) over an unencrypted connection. Use the site's https:// address."
        case .invalidCredentials:
            "That username or Application Password didn't work. Check them, or create a new Application Password under Users, Profile."
        case .authorizationHeaderStripped:
            "The site's server is dropping sign-in details before WordPress sees them. Your host can fix this; it's usually an Apache or CGI setting for the Authorization header."
        case .notAllowedToPost:
            "This account can't write posts on this site. Ask an administrator for the Author role or higher."
        case .server(let status):
            "The site answered with an error (HTTP \(status)). Try again in a moment."
        case .unexpectedResponse:
            "The site sent back something NotchPress didn't understand. Try again in a moment."
        case .timedOut:
            "Signing in took too long. Please try again."
        case .keychain(let status):
            "NotchPress couldn't use the Keychain (error \(status))."
        }
    }
}
