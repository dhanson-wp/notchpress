import NPCore
import SwiftUI

/// The bottom row: ways to bring things in on the left, the send button on the right.
struct ComposerFooter: View {
    @Bindable var store: AppStore

    var body: some View {
        HStack(spacing: 2) {
            IconButton(symbol: "paperclip", help: "Attach images, video, or audio") { store.pickFiles() }
            IconButton(symbol: "photo.on.rectangle.angled", help: "Media library") { store.openLibrary() }
            if store.settings.clipboardTray {
                IconButton(symbol: "doc.on.clipboard", help: "Things you copied recently") {
                    withAnimation(Motion.resize) { store.route = .clipboard }
                }
            }
            IconButton(symbol: "link.badge.plus", help: "Grab the link from your browser's current tab") { store.grabTab() }
            if store.services.aiAvailable { aiMenu }
            IconButton(symbol: "slider.horizontal.3", help: "Publishing options", active: store.showOptions) {
                withAnimation(Motion.resize) { store.showOptions.toggle() }
            }

            Spacer(minLength: 8)

            trailingStatus
            if store.draft.canSaveAsSiteDraft {
                SaveDraftButton(store: store)
                    .padding(.trailing, 4)
                    .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .trailing)))
            }
            SendButton(store: store)
        }
        .animation(Motion.resize, value: store.draft.canSaveAsSiteDraft)
    }

    private var aiMenu: some View {
        Menu {
            Button("Suggest titles") { store.runAI(.titles) }
            Button("Suggest tags") { store.runAI(.tags) }
            Button("Proofread") { store.runAI(.proofread) }
            if store.draft.format == .link, store.draft.linkURL != nil { Button("Summarize the link") { store.runAI(.summarizeLink) } }
            if store.draft.media.contains(where: { $0.kind == .image && $0.alt.isEmpty }) { Button("Write missing alt text") { store.runAI(.allAltText) } }
        } label: {
            ZStack {
                if store.aiBusy != nil {
                    ProgressView().controlSize(.small).scaleEffect(0.6)
                } else {
                    Image(systemName: "sparkles").font(.system(size: 13.5, weight: .medium)).foregroundStyle(Theme.textSecondary)
                }
            }
            .frame(width: 30, height: 30)
            .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(store.aiBusy != nil)
        .help(store.aiBusy ?? "AI actions")
        .accessibilityLabel(store.aiBusy ?? "AI actions")
    }

    @ViewBuilder private var trailingStatus: some View {
        if let checking = store.trashChecking, checking.draftID == store.draft.id {
            TrashCheckingRow(host: store.site?.host ?? "the site")
                .padding(.trailing, 10)
                .transition(.notchSwap)
        } else if let pending = store.pendingTrash {
            TrashUndoBar(store: store, pending: pending)
                .padding(.trailing, 10)
                .transition(.notchSwap)
                .id(pending.id)
        } else if let notice = store.notice {
            Text(notice.text)
                .font(Theme.caption)
                .foregroundStyle(notice.isError ? Theme.danger : Theme.textSecondary)
                .lineLimit(2)
                .multilineTextAlignment(.trailing)
                .padding(.trailing, 8)
                .transition(.notchSwap)
                .id(notice.id)
        } else if case .failed(let message) = store.publish {
            Text(message).font(Theme.caption).foregroundStyle(Theme.danger).lineLimit(2).multilineTextAlignment(.trailing).padding(.trailing, 8)
                .transition(.notchSwap)
        } else if [.status, .aside].contains(store.draft.format), !store.draft.body.isEmpty {
            Text("\(store.draft.body.count)")
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(store.draft.body.count > 500 ? Theme.warning : Theme.textTertiary)
                .contentTransition(.numericText())
                .padding(.trailing, 10)
                .accessibilityLabel("\(store.draft.body.count) characters")
        } else if case .schedule(let date) = store.draft.intent {
            Label(date.formatted(date: .abbreviated, time: .shortened), systemImage: "clock")
                .font(Theme.caption).foregroundStyle(Theme.textSecondary).padding(.trailing, 8)
        }
    }
}

/// Saves the post to the site as a draft without changing what the send button does,
/// so a post can be started now and published or scheduled later.
struct SaveDraftButton: View {
    @Bindable var store: AppStore

    private var title: String { store.draft.remoteID == nil ? "Save draft" : "Update draft" }

    var body: some View {
        PillButton(title: title) { store.saveDraftToSite() }
            .disabled(store.site == nil || store.publish.isWorking)
            .keyboardShortcut("s", modifiers: .command)
            .help("Save to your site as a draft (Command-S). Open it again from Drafts to keep going.")
            .accessibilityLabel(title)
    }
}

/// The send button. Its label follows what will happen; the chevron changes that.
struct SendButton: View {
    @Bindable var store: AppStore
    @State private var hovering = false

    private var title: String {
        // Only a post that's already live gets "Update". A draft on the site still says Publish or Schedule.
        if store.draft.remoteID != nil, store.draft.sync != .local, store.draft.isLiveOnSite || store.draft.intent == .draft {
            switch store.draft.intent {
            case .draft: return "Update draft"
            case .publish: return "Update"
            case .schedule: return "Reschedule"
            case .privatePost: return "Update"
            }
        }
        switch store.draft.intent {
        case .draft: return "Save draft"
        case .publish: return "Publish"
        case .schedule: return "Schedule"
        case .privatePost: return "Publish privately"
        }
    }
    private var canSend: Bool { !store.draft.isEmpty && store.site != nil && !store.publish.isWorking }

    var body: some View {
        HStack(spacing: 1) {
            Button { store.send() } label: {
                HStack(spacing: 6) {
                    switch store.publish {
                    case .working(let label, _):
                        ProgressView().controlSize(.small).scaleEffect(0.62).frame(width: 12, height: 12).colorScheme(.dark)
                        Text(label).font(Theme.font(13, .semibold)).contentTransition(.interpolate)
                    case .done(let label, _):
                        Image(systemName: "checkmark").font(.system(size: 11, weight: .bold))
                            .transition(.scale(scale: 0.4).combined(with: .opacity))
                        Text(label).font(Theme.font(13, .semibold))
                    default:
                        Text(title).font(Theme.font(13, .semibold)).contentTransition(.interpolate)
                    }
                }
                .foregroundStyle(.white)
                .padding(.leading, 15).padding(.trailing, 11)
                .frame(height: 30)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .disabled(!canSend)
            .keyboardShortcut(.return, modifiers: .command)
            .help("Send (Command-Return)")

            Rectangle().fill(.white.opacity(0.22)).frame(width: 1, height: 14)

            Menu {
                Button("Publish now") { store.draft.intent = .publish }
                Button("Schedule…") {
                    if case .schedule = store.draft.intent {} else { store.draft.intent = .schedule(OptionsPanel.nextHour()) }
                    withAnimation(Motion.resize) { store.showOptions = true }
                }
                Button("Save as a draft on the site") { store.draft.intent = .draft }
                Button("Publish privately") { store.draft.intent = .privatePost }
            } label: {
                Image(systemName: "chevron.down").font(.system(size: 8.5, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 28, height: 30).contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Choose what the button does")
            .accessibilityLabel("Choose what the send button does")
        }
        .background(background, in: Capsule())
        .opacity(canSend || store.publish != .idle ? 1 : 0.45)
        .onHover { hovering = $0 }
        .animation(Motion.micro, value: hovering)
        .animation(Motion.snap, value: store.publish)
        .animation(Motion.snap, value: title)
    }

    private var background: Color {
        if case .done = store.publish { return Theme.success.opacity(0.85) }
        return hovering && canSend ? Theme.accentBright.opacity(0.92) : Theme.accent
    }
}
