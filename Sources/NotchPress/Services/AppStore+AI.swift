import AppKit
import NPAI
import NPCore
import SwiftUI

enum AIAction: Equatable {
    case titles, tags, proofread, summarizeLink
    case altText(UUID)
    case allAltText

    var label: String {
        switch self {
        case .titles: "Thinking of titles…"
        case .tags: "Picking tags…"
        case .proofread: "Proofreading…"
        case .summarizeLink: "Reading the link…"
        case .altText, .allAltText: "Describing the image…"
        }
    }
}

extension AppStore {
    /// Runs a one-click AI action with the provider the person chose in Settings.
    func runAI(_ action: AIAction) {
        guard aiBusy == nil else { return }
        let id = draft.id
        aiBusy = action.label
        Task {
            defer { aiBusy = nil }
            do {
                let actions = try services.actions()
                switch action {
                case .titles:
                    let ideas = try await actions.titleIdeas(for: draft)
                    guard draft.id == id else { return }
                    withAnimation(Motion.resize) { aiTitleIdeas = ideas }
                case .tags:
                    let existing = site.flatMap { knownTerms[$0.id]?["post_tag"] }?.map(\.name) ?? []
                    let ideas = try await actions.suggestTags(for: draft, existingTags: existing)
                    guard draft.id == id else { return }
                    let taken = Set((draft.termNames["post_tag"] ?? []).map { $0.lowercased() })
                    withAnimation(Motion.resize) { aiTagIdeas = ideas.filter { !taken.contains($0.lowercased()) } }
                case .proofread:
                    let original = draft.body
                    guard !original.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                    let fixed = try await actions.proofread(original)
                    guard draft.id == id, draft.body == original else { return }
                    if fixed == original { say("Looks clean. Nothing to fix.") }
                    else { withAnimation(Motion.resize) { draft.body = fixed }; say("Proofread.") }
                case .summarizeLink:
                    guard let preview = draft.linkPreview ?? draft.linkURL.map({ LinkPreview(url: $0) }) else { return }
                    let summary = try await actions.summarizeLink(preview: preview, pageText: nil)
                    guard draft.id == id else { return }
                    withAnimation(Motion.resize) { draft.body = draft.body.isEmpty ? summary : draft.body + "\n\n" + summary }
                case .altText(let mediaID):
                    try await describe(mediaID, with: actions, draftID: id)
                case .allAltText:
                    for item in draft.media where item.kind == .image && item.alt.isEmpty {
                        try await describe(item.id, with: actions, draftID: id)
                    }
                }
            } catch {
                say((error as? LocalizedError)?.errorDescription ?? error.localizedDescription, isError: true)
            }
        }
    }

    private func describe(_ mediaID: UUID, with actions: ComposerActions, draftID: UUID) async throws {
        guard let item = draft.media.first(where: { $0.id == mediaID }), let file = item.localURL else { return }
        // Send a small copy: enough for a description, cheaper and faster than the original.
        let data: Data? = await Task.detached(priority: .userInitiated) {
            guard let image = Media.thumbnail(for: file, maxPixel: 1024) else { return nil }
            return NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.8])
        }.value
        guard let data else { return }
        let context = draft.body.isEmpty ? nil : String(draft.body.prefix(500))
        let alt = try await actions.altText(imageData: data, mimeType: "image/jpeg", context: context)
        // Don't write over alt text typed while the model was thinking.
        guard draft.id == draftID, let index = draft.media.firstIndex(where: { $0.id == mediaID }), draft.media[index].alt.isEmpty else { return }
        draft.media[index].alt = alt
    }
}
