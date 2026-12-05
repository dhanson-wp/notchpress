import SwiftUI

/// First run: connect a site without leaving the notch.
struct WelcomeView: View {
    @Bindable var store: AppStore
    @State private var address = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Post from the notch").font(Theme.font(19, .semibold)).foregroundStyle(Theme.text)
                Text("Connect a WordPress site to start. You can add more later in Settings.")
                    .font(Theme.font(13)).foregroundStyle(Theme.textSecondary)
            }

            HStack(spacing: 8) {
                Image(systemName: "globe").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.textTertiary)
                NotchField(placeholder: "yoursite.com", text: $address, font: Theme.font(14)) { connect() }
                PillButton(title: "Connect", kind: .primary, busy: isBusy) { connect() }
                    .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty || isBusy)
            }
            .padding(.leading, 12).padding(.trailing, 4)
            .frame(height: 38)
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            switch store.addSiteState {
            case .idle: EmptyView()
            case .working(let text), .waitingForBrowser(let text):
                Label(text, systemImage: "arrow.up.forward.app").font(Theme.caption).foregroundStyle(Theme.textSecondary).transition(.notchSwap)
            case .failed(let text):
                Label(text, systemImage: "exclamationmark.triangle").font(Theme.caption).foregroundStyle(Theme.danger)
                    .fixedSize(horizontal: false, vertical: true).transition(.notchSwap)
            }

            HStack(spacing: 8) {
                if store.services.wpcomAvailable {
                    PillButton(title: "Sign in with WordPress.com", symbol: "person.crop.circle") { store.connectWPCom() }
                }
                Spacer()
                Text("Self-hosted sites use an application password you approve in your browser.")
                    .font(Theme.font(11)).foregroundStyle(Theme.textTertiary).multilineTextAlignment(.trailing).frame(maxWidth: 250, alignment: .trailing)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 6)
        .padding(.bottom, 16)
        .animation(Motion.resize, value: store.addSiteState)
    }

    private var isBusy: Bool {
        switch store.addSiteState {
        case .working, .waitingForBrowser: true
        default: false
        }
    }

    private func connect() {
        let value = address.trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty else { return }
        store.connectSite(address: value)
    }
}
