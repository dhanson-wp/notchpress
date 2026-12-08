import NPCore
import NPFediverse
import SwiftUI

/// Follow a blog: in the WordPress.com Reader, and on the fediverse from your own site.
struct FollowCardView: View {
    @Bindable var store: AppStore
    @FocusState private var fieldFocused: Bool

    private var model: FollowModel { store.follow }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch model.stage {
            case .empty: empty
            case .finding: finding
            case .ready, .sent: card
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 4)
        .padding(.bottom, 14)
    }

    // MARK: Empty

    @ViewBuilder private var empty: some View {
        HStack(spacing: 8) {
            backButton
            Text("Follow a blog").font(Theme.font(15, .semibold)).foregroundStyle(Theme.text)
            Spacer()
        }

        HStack(spacing: 8) {
            Image(systemName: "person.crop.circle.badge.plus").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.textTertiary)
            NotchField(placeholder: "Paste a blog URL or a handle like @name@site", text: Bindable(model).input, font: Theme.font(14)) { find() }
                .focused($fieldFocused)
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onAppear { fieldFocused = true }
        .onChange(of: store.focusToken) { _, _ in fieldFocused = true }

        if let error = model.findError {
            Text(error).font(Theme.caption).foregroundStyle(Theme.danger)
                .fixedSize(horizontal: false, vertical: true)
                .transition(.notchSwap)
        }

        HStack(spacing: 8) {
            PillButton(title: "Grab tab", symbol: "link.badge.plus") { store.grabTabForFollow() }
                .help("Use the link from your browser's current tab")
            if let url = model.tabURL, url.absoluteString != model.input.trimmingCharacters(in: .whitespacesAndNewlines) {
                Button { model.input = url.absoluteString; model.findError = nil } label: {
                    Chip(text: "In \(model.tabBrowser?.isEmpty == false ? model.tabBrowser! : "your browser"): \(FollowModel.host(url))", symbol: "macwindow")
                }
                .buttonStyle(PressableStyle())
                .help("Use \(url.absoluteString)")
            }
            if let url = model.clipboardURL, url != model.tabURL, url.absoluteString != model.input.trimmingCharacters(in: .whitespacesAndNewlines) {
                Button { model.input = url.absoluteString; model.findError = nil } label: {
                    Chip(text: "On your clipboard: \(FollowModel.host(url))", symbol: "doc.on.clipboard")
                }
                .buttonStyle(PressableStyle())
                .help("Use \(url.absoluteString)")
            }
            Spacer(minLength: 8)
            PillButton(title: "Find blog", kind: .primary) { find() }
                .disabled(model.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .keyboardShortcut(.defaultAction)
        }
        .padding(.top, 2)
    }

    private func find() { store.findBlog(model.input) }

    private var backButton: some View {
        Button { store.closeFollow() } label: {
            Label("Back", systemImage: "chevron.left").font(Theme.font(12, .medium)).foregroundStyle(Theme.textSecondary)
                .padding(.vertical, 4).contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }

    // MARK: Finding

    @ViewBuilder private var finding: some View {
        HStack(spacing: 12) {
            Shimmer(radius: 11).frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 6) {
                Shimmer().frame(width: 160, height: 13)
                Shimmer().frame(width: 96, height: 10)
            }
            Spacer()
        }
        Shimmer(radius: 10).frame(height: 44)
        Shimmer(radius: 10).frame(height: 44)
        HStack {
            Text("Looking for \(model.findingHost.map { "\($0)'s" } ?? "the blog's") fediverse account and feed…")
                .font(Theme.caption).foregroundStyle(Theme.textSecondary)
            Spacer()
            PillButton(title: "Cancel") { store.cancelFindBlog() }
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: The card

    @ViewBuilder private var card: some View {
        if let found = model.discovery {
            HStack(spacing: 12) {
                FollowSiteIcon(name: found.siteName ?? found.host, url: found.siteIconURL ?? model.actor?.iconURL, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(found.siteName ?? found.host).font(Theme.font(15, .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                    Text(found.host).font(Theme.font(12)).foregroundStyle(Theme.textSecondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                IconButton(symbol: "xmark", help: "Close", size: 24) { store.closeFollow() }
            }
            .padding(.bottom, 2)

            if model.nothingPossible {
                Text("\(store.site?.host ?? "This site") can't follow blogs yet. Connect a WordPress.com account to follow in Reader, or turn on the ActivityPub plugin on your site to follow on the fediverse.")
                    .font(Theme.font(13)).foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 4)
            }
            if model.fediverseOffered { fediverseRow }
            if model.readerAvailable { readerRow } else { readerUnavailableRow }
            footer
        }
    }

    private var sent: Bool { model.stage == .sent }

    private var fediverseRow: some View {
        let model = Bindable(model)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                CheckBox(isOn: model.fediverseOn, label: "Follow on the fediverse")
                    .disabled(self.model.actor == nil || sent)
                Text("Fediverse").font(Theme.font(13, .medium)).foregroundStyle(Theme.text).frame(width: 70, alignment: .leading)
                if let actor = self.model.actor {
                    actorPicker(actor)
                } else {
                    Text("No fediverse account found").font(Theme.font(13)).foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 8)
                if let result = self.model.fediverseResult {
                    resultLabel(result) { store.retryFediverseFollow() }
                } else if self.model.actor != nil {
                    Text(sent ? "Not followed" : "Opens your Following screen").font(Theme.caption).foregroundStyle(Theme.textTertiary).lineLimit(1)
                }
            }
            if self.model.showsChoices, self.model.actors.count > 1 {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(self.model.actors) { choice in
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).opacity(choice.id == self.model.actor?.id ? 1 : 0)
                            Text(choice.mention).font(Theme.font(12.5, .medium))
                            Text(Self.kindLabel(choice)).font(Theme.font(11.5)).foregroundStyle(Theme.textTertiary)
                        }
                        .foregroundStyle(Theme.text)
                        .padding(.horizontal, 10).frame(height: 26)
                    }
                }
                .padding(.vertical, 4)
                .background(Theme.fillHover, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .padding(.leading, 106)
            }
            if let actor = self.model.actor, !actor.resolves, !sent || self.model.handedOff {
                Label(FollowModel.actorNotAnswering, systemImage: "exclamationmark.triangle").font(Theme.caption).foregroundStyle(Theme.warning)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 26)
            }
            if let hint = self.model.fediverseHint, self.model.actor != nil, !sent || self.model.handedOff {
                Label(hint, systemImage: "info.circle").font(Theme.caption).foregroundStyle(Theme.warning)
                    .padding(.leading, 26)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(minHeight: 44)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .opacity(self.model.actor == nil ? 0.7 : 1)
    }

    /// The handle. With more than one account it's a menu: the blog first, then its authors.
    @ViewBuilder private func actorPicker(_ actor: FediverseActor) -> some View {
        if model.actors.count > 1, !sent {
            Menu {
                ForEach(model.actors) { choice in
                    Button { model.actorID = choice.id } label: {
                        let title = "\(choice.mention)  (\(Self.kindLabel(choice)))"
                        if choice.id == actor.id { Label(title, systemImage: "checkmark") } else { Text(title) }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Text(actor.mention).font(Theme.font(12, .medium)).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 7.5, weight: .bold)).foregroundStyle(Theme.textTertiary)
                }
                .foregroundStyle(Theme.accentBright)
                .padding(.horizontal, 9)
                .frame(height: 24)
                .background(Theme.fill, in: Capsule())
                .contentShape(Capsule())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Choose which account to follow")
            .accessibilityLabel("Account to follow: \(actor.mention), \(actor.kind == .blog ? "blog" : "author"). Change account.")
            Text(Self.kindLabel(actor)).font(Theme.caption).foregroundStyle(Theme.textTertiary)
        } else {
            Chip(text: actor.mention, tint: Theme.accentBright)
        }
    }

    /// Blog or Author, and a word when the account's own address doesn't answer.
    private static func kindLabel(_ actor: FediverseActor) -> String {
        (actor.kind == .blog ? "Blog" : "Author") + (actor.resolves ? "" : ", not answering")
    }

    private var readerRow: some View {
        let model = Bindable(model)
        return HStack(spacing: 10) {
            CheckBox(isOn: model.readerOn, label: "Follow in the Reader").disabled(sent)
            Text("Reader").font(Theme.font(13, .medium)).foregroundStyle(Theme.text).frame(width: 70, alignment: .leading)
            if let url = self.model.readerURL {
                Text(FollowModel.display(url)).font(Theme.font(13)).foregroundStyle(Theme.textSecondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 8)
            if let result = self.model.readerResult {
                resultLabel(result) { store.retryReaderFollow() }
            } else if sent {
                Text("Not followed").font(Theme.caption).foregroundStyle(Theme.textTertiary)
            } else {
                emailMenu
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    /// Shown in place of the Reader row when no WordPress.com account is connected, so the row
    /// never just goes missing.
    private var readerUnavailableRow: some View {
        HStack(spacing: 10) {
            CheckBox(isOn: .constant(false), label: "Follow in the Reader").disabled(true)
            Text("Reader").font(Theme.font(13, .medium)).foregroundStyle(Theme.text).frame(width: 70, alignment: .leading)
            if !model.canConnect {
                Text(FollowModel.readerCantSignIn).font(Theme.font(13)).foregroundStyle(Theme.textSecondary).lineLimit(1)
                    .help("WordPress.com sign-in needs app keys that this copy of NotchPress was built without.")
                Spacer(minLength: 8)
            } else if model.connecting {
                Text(connectingText).font(Theme.font(13)).foregroundStyle(connectFailed ? Theme.danger : Theme.textSecondary).lineLimit(2)
                Spacer(minLength: 8)
                PillButton(title: connectFailed ? "Try again" : "Cancel") { connectFailed ? store.connectWPComForReader() : store.cancelReaderSignIn() }
            } else {
                Text(FollowModel.readerNeedsAccount).font(Theme.font(13)).foregroundStyle(Theme.textSecondary).lineLimit(1)
                Spacer(minLength: 8)
                PillButton(title: "Connect") { store.connectWPComForReader() }
                    .help("Sign in to WordPress.com in your browser. Your connected sites stay as they are.")
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var connectFailed: Bool { if case .failed = store.addSiteState { true } else { false } }
    private var connectingText: String {
        switch store.addSiteState {
        case .failed(let message): message
        case .working(let label): label
        case .waitingForBrowser, .idle: "Sign in to WordPress.com in your browser, and you'll land back here."
        }
    }

    private var emailMenu: some View {
        Menu {
            Button { model.emails = false } label: { if !model.emails { Label("No emails", systemImage: "checkmark") } else { Text("No emails") } }
            Button { model.emails = true } label: { if model.emails { Label("Emails on", systemImage: "checkmark") } else { Text("Emails on") } }
            // Only for an account that was signed in to just for the Reader. One that has sites is
            // signed out by removing those sites in Settings.
            let bare = store.readerOnlyAccounts
            if !bare.isEmpty {
                Divider()
                ForEach(bare) { account in
                    Button("Forget WordPress.com account \(account.displayName)") { store.forgetWPComAccount(account) }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(model.emails ? "Emails on" : "No emails").font(Theme.font(12, .medium))
                Image(systemName: "chevron.down").font(.system(size: 7.5, weight: .bold)).foregroundStyle(Theme.textTertiary)
            }
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(Theme.fill, in: Capsule())
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(!model.readerOn)
        .help("Whether WordPress.com emails you this blog's new posts")
        .accessibilityLabel("New post emails: \(model.emails ? "on" : "off")")
    }

    @ViewBuilder private func resultLabel(_ result: FollowModel.RowResult, retry: @escaping () -> Void) -> some View {
        switch result {
        case .working:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small).scaleEffect(0.6).frame(width: 14, height: 14)
                Text("Following…").font(Theme.caption).foregroundStyle(Theme.textSecondary)
            }
        case .done(let text):
            HStack(spacing: 6) {
                CheckBadge()
                Text(text).font(Theme.font(12, .medium)).foregroundStyle(Theme.text).lineLimit(1)
            }
            .accessibilityElement(children: .combine)
        case .failed(let message):
            HStack(spacing: 8) {
                Text(message).font(Theme.caption).foregroundStyle(Theme.danger)
                    .lineLimit(2).multilineTextAlignment(.trailing).frame(maxWidth: 250, alignment: .trailing)
                PillButton(title: "Retry", action: retry)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Text(footerText).font(Theme.caption).foregroundStyle(Theme.textSecondary).lineLimit(2)
                .contentTransition(.interpolate)
            Spacer(minLength: 8)
            PillButton(title: "Post about this") { store.postAboutFollow() }
                .help("Start a link post about this blog instead")
            if sent {
                PillButton(title: model.isWorking ? "Following" : "Done", kind: .primary, busy: model.isWorking) { store.closeFollow(closingNotch: true) }
                    .disabled(model.isWorking)
                    .keyboardShortcut(.defaultAction)
            } else {
                PillButton(title: "Follow", kind: .primary) { store.followBlog() }
                    .disabled(!model.willFollowFediverse && !model.willFollowReader)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.top, 4)
    }

    private var footerText: String {
        if model.handedOff, !model.isWorking { return "Press Follow on the page that opened to finish." }
        if model.nothingPossible { return "" }
        return "Following from \(store.site?.host ?? "your site")"
    }
}

/// A small square tick box, for rows where a switch would be too heavy.
struct CheckBox: View {
    @Binding var isOn: Bool
    var label: String
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button { isOn.toggle() } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(isOn ? Theme.accent : .clear)
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .strokeBorder(isOn ? Theme.accent : Theme.fillStrong, lineWidth: 1.5)
                if isOn {
                    Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                        .transition(.opacity)
                }
            }
            .frame(width: 16, height: 16)
            .opacity(enabled ? 1 : 0.45)
            .contentShape(Rectangle().inset(by: -6))
        }
        .buttonStyle(PressableStyle(scale: 0.9))
        .animation(Motion.micro, value: isOn)
        .accessibilityLabel(label)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }
}

/// A blog's icon, with its first letter underneath until (or in case) the picture never loads.
struct FollowSiteIcon: View {
    var name: String
    var url: URL?
    var size: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(Theme.fillStrong)
            Text(String(name.prefix(1)).uppercased()).font(.system(size: size * 0.5, weight: .bold)).foregroundStyle(Theme.text)
            if let url {
                AsyncImage(url: url) { image in image.resizable().scaledToFill() } placeholder: { Color.clear }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
        .accessibilityHidden(true)
    }
}
