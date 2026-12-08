import Foundation

/// A WordPress.com account NotchPress is signed in to, kept so the Reader can use it even when
/// none of its sites have been added. Only who it is: the token lives in the Keychain.
public struct WPComAccountRecord: Codable, Hashable, Sendable, Identifiable {
    /// The WordPress.com user id, as text.
    public var id: String
    public var displayName: String
    /// The account's Gravatar, shown beside "Signed in as". Missing in records saved before 0.5.
    public var avatarURL: URL?

    public init(id: String, displayName: String, avatarURL: URL? = nil) {
        self.id = id; self.displayName = displayName; self.avatarURL = avatarURL
    }

    /// The Keychain name of this account's token. The same one its sites use.
    public var credentialKey: String { "wpcom:\(id)" }

    /// The list with this account added, or its name refreshed when it's already there.
    public static func upserting(_ account: WPComAccountRecord, into list: [WPComAccountRecord]) -> [WPComAccountRecord] {
        var out = list
        if let index = out.firstIndex(where: { $0.id == account.id }) { out[index] = account } else { out.append(account) }
        return out
    }
}
