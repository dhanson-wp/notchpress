import Foundation
import NPCore

/// Where an AI app wants media to come from.
public enum MCPMediaSource: Sendable, Hashable {
    /// A file on this Mac.
    case file(URL)
    /// A file on the web, which the app downloads.
    case remote(URL)
}

/// What happened when an AI app asked to publish.
public enum MCPPublishOutcome: Sendable, Hashable {
    /// The draft is showing in the notch, waiting for the person to click Publish.
    case waitingForApproval
    case published(URL?)
    case scheduled(Date)
    /// The draft's intent was "draft", so it was saved to the site as a draft.
    case savedAsDraft
}

/// The app side of the MCP server. NotchPress implements this; the MCP server only validates input and formats output.
public protocol MCPToolHost: Sendable {
    func listSites() async throws -> [Site]
    func listDrafts() async throws -> [Draft]
    func draft(id: UUID) async throws -> Draft?
    /// Creates or updates the draft and shows it in the notch. Returns the stored copy.
    func saveDraft(_ draft: Draft) async throws -> Draft
    func attachMedia(draftID: UUID, source: MCPMediaSource, alt: String?, caption: String?) async throws -> Draft
    /// Sends the draft through the person's publish flow. Unless they turned it off, this waits for a click in the notch.
    func requestPublish(draftID: UUID) async throws -> MCPPublishOutcome
    /// Existing term names on the site that match the query.
    func searchTerms(siteID: UUID, taxonomy: String, query: String) async throws -> [String]
}

/// Errors a host can throw that become helpful tool errors for the model.
public enum MCPHostError: Error, LocalizedError, Sendable, Hashable {
    case appNotRunning
    case notFound(String)
    case message(String)

    public var errorDescription: String? {
        switch self {
        case .appNotRunning: "Open NotchPress first. It needs to be running for AI apps to draft posts."
        case .notFound(let m): m
        case .message(let m): m
        }
    }
}

/// Stands in for the app when it isn't running (used by the stdio bridge).
struct OfflineToolHost: MCPToolHost {
    func listSites() async throws -> [Site] { throw MCPHostError.appNotRunning }
    func listDrafts() async throws -> [Draft] { throw MCPHostError.appNotRunning }
    func draft(id: UUID) async throws -> Draft? { throw MCPHostError.appNotRunning }
    func saveDraft(_ draft: Draft) async throws -> Draft { throw MCPHostError.appNotRunning }
    func attachMedia(draftID: UUID, source: MCPMediaSource, alt: String?, caption: String?) async throws -> Draft { throw MCPHostError.appNotRunning }
    func requestPublish(draftID: UUID) async throws -> MCPPublishOutcome { throw MCPHostError.appNotRunning }
    func searchTerms(siteID: UUID, taxonomy: String, query: String) async throws -> [String] { throw MCPHostError.appNotRunning }
}
