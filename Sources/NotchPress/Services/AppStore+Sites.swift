import AppKit
import NPAuth
import NPCore
import NPWordPress
import SwiftUI

extension AppStore {
    private func describe(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }

    // MARK: Self-hosted: Application Passwords

    /// Finds the site and opens its own approve screen in the browser. The browser hands the new
    /// application password straight back through the notchpress:// scheme.
    func connectSite(address: String) {
        withAnimation(Motion.resize) { addSiteState = .working("Looking for the site…") }
        Task {
            do {
                let flow = ApplicationPasswordFlow()
                let discovered = try await flow.discover(address)
                let state = UUID().uuidString
                let url = try flow.requireAuthorizationURL(for: discovered, state: state)
                services.pendingAppPassword = (flow, discovered, state)
                withAnimation(Motion.resize) { addSiteState = .waitingForBrowser("Approve NotchPress on \(discovered.homeURL.host() ?? "your site"), and you'll land back here.") }
                notch?.holdOpen = false
                NSWorkspace.shared.open(url)
            } catch {
                withAnimation(Motion.resize) { addSiteState = .failed(describe(error)) }
            }
        }
    }

    func finishApplicationPassword(callback: URL) {
        guard let pending = services.pendingAppPassword else { return }
        Task {
            do {
                let approved = try pending.flow.parseCallback(callback, expectedState: pending.state)
                services.pendingAppPassword = nil
                try await addSelfHosted(flow: pending.flow, discovered: pending.site, username: approved.username, password: approved.password)
            } catch AuthError.cancelled {
                services.pendingAppPassword = nil
                withAnimation(Motion.resize) { addSiteState = .idle }
            } catch {
                withAnimation(Motion.resize) { addSiteState = .failed(describe(error)) }
                services.showSettings(.sites)
            }
        }
    }

    /// The fallback: the person made an application password by hand and pasted it.
    func connectManually(address: String, username: String, password: String) {
        withAnimation(Motion.resize) { addSiteState = .working("Checking the password…") }
        Task {
            do {
                let flow = ApplicationPasswordFlow()
                let discovered = try await flow.discover(address)
                try await addSelfHosted(flow: flow, discovered: discovered, username: username, password: password)
            } catch {
                withAnimation(Motion.resize) { addSiteState = .failed(describe(error)) }
            }
        }
    }

    private func addSelfHosted(flow: ApplicationPasswordFlow, discovered: DiscoveredSite, username: String, password: String) async throws {
        withAnimation(Motion.resize) { addSiteState = .working("Reading what the site supports…") }
        let user = try await flow.verify(apiRoot: discovered.apiRoot, username: username, password: password)
        var site = flow.makeSite(from: discovered, username: username)
        if let existing = sites.first(where: { $0.kind == .selfHosted && $0.apiRoot == site.apiRoot }) { site.id = existing.id }
        let credential = SiteCredential.applicationPassword(username: username, password: password)
        try services.credentials.save(credential, for: site.credentialKey)
        site.capabilities = (try? await WordPressClient(site: site, credential: credential).discoverCapabilities()) ?? site.capabilities
        site.capabilities.canPublish = site.capabilities.canPublish && user.canPublish
        site.capabilities.canUploadFiles = site.capabilities.canUploadFiles && user.canUpload
        site.capabilitiesUpdatedAt = Date()
        added(site)
    }

    private func added(_ site: Site) {
        upsert(site)
        selectSite(site.id)
        withAnimation(Motion.resize) { addSiteState = .idle }
        settings.hasSeenWelcome = true
        NSApp.activate(ignoringOtherApps: true)
        notch?.open(.command)
        say("Connected to \(site.host).")
        focusToken += 1
    }

    // MARK: WordPress.com

    func connectWPCom() {
        guard let config = services.wpcomConfig, config.isUsable else {
            withAnimation(Motion.resize) { addSiteState = .failed("This build has no WordPress.com app set up. See the README, or connect with a site address instead.") }
            return
        }
        withAnimation(Motion.resize) { addSiteState = .waitingForBrowser("Sign in to WordPress.com in your browser, and you'll land back here.") }
        let oauth = WPComOAuth(config: config)
        let state = oauth.makeState()
        Task {
            do {
                if let server = oauth.makeLoopbackServer() {
                    _ = try await server.start()
                    NSWorkspace.shared.open(oauth.authorizationURL(state: state))
                    let callback = try await server.waitForCallback()
                    try await completeWPCom(oauth: oauth, state: state, callback: callback)
                } else {
                    services.pendingOAuth = (oauth, state)
                    NSWorkspace.shared.open(oauth.authorizationURL(state: state))
                }
            } catch AuthError.cancelled {
                withAnimation(Motion.resize) { addSiteState = .idle }
            } catch {
                withAnimation(Motion.resize) { addSiteState = .failed(describe(error)) }
            }
        }
    }

    /// Lists the sites of an account NotchPress is already signed in to, without a trip to the browser.
    /// Falls back to a fresh sign-in when the saved token can't be read or no longer works.
    func addSitesFromWPCom(_ account: WPComAccountRecord) {
        guard case .bearer(let token)? = try? services.credentials.load(for: account.credentialKey) else { connectWPCom(); return }
        withAnimation(Motion.resize) { addSiteState = .working("Loading your WordPress.com sites…") }
        Task {
            do {
                let wpcom = WPComAccount(token: token)
                let me = try await wpcom.me()
                let found = try await wpcom.sites(accountID: String(me.id))
                wpcomAccounts = WPComAccountRecord.upserting(WPComAccountRecord(id: String(me.id), displayName: me.displayName, avatarURL: me.avatarURL), into: wpcomAccounts)
                persistence.saveWPComAccounts(wpcomAccounts)
                withAnimation(Motion.resize) {
                    wpcomCandidates = found.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
                    addSiteState = .idle
                }
            } catch {
                // Most likely the token was revoked on WordPress.com: signing in again replaces it.
                connectWPCom()
            }
        }
    }

    func finishWPComSignIn(callback: URL) {
        guard let pending = services.pendingOAuth else { return }
        services.pendingOAuth = nil
        Task {
            do { try await completeWPCom(oauth: pending.oauth, state: pending.state, callback: callback) }
            catch AuthError.cancelled { withAnimation(Motion.resize) { addSiteState = .idle } }
            catch { withAnimation(Motion.resize) { addSiteState = .failed(describe(error)) } }
        }
    }

    private func completeWPCom(oauth: WPComOAuth, state: String, callback: URL) async throws {
        let code = try oauth.parseCallback(callback, expectedState: state)
        withAnimation(Motion.resize) { addSiteState = .working("Finishing sign-in…") }
        let token = try await oauth.exchange(code: code, state: state)
        let account = WPComAccount(token: token)
        let me = try await account.me()
        let found = try await account.sites(accountID: String(me.id))
        try services.credentials.save(.bearer(token: token), for: "wpcom:\(me.id)")
        // Remember the account itself, so the Reader can use it even if no site of it is added.
        wpcomAccounts = WPComAccountRecord.upserting(WPComAccountRecord(id: String(me.id), displayName: me.displayName, avatarURL: me.avatarURL), into: wpcomAccounts)
        persistence.saveWPComAccounts(wpcomAccounts)
        if follow.connecting {
            // Signed in from the Follow card: that was for the Reader, so skip the site list and go back.
            finishReaderSignIn(name: me.displayName)
            return
        }
        withAnimation(Motion.resize) {
            wpcomCandidates = found.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            addSiteState = .idle
        }
        NSApp.activate(ignoringOtherApps: true)
        services.showSettings(.sites)
    }

    /// The connected site a WordPress.com sign-in candidate is, by WordPress.com ID or by address.
    func existingSite(matching candidate: Site) -> Site? {
        sites.first { existing in
            (existing.kind == .wpcom && existing.wpcomSiteID != nil && existing.wpcomSiteID == candidate.wpcomSiteID)
                || existing.host.caseInsensitiveCompare(candidate.host) == .orderedSame
        }
    }

    /// Adds the WordPress.com sites the person ticked, reading what each supports.
    func addWPComSites(_ chosen: [Site]) {
        withAnimation(Motion.resize) { addSiteState = .working("Reading what \(chosen.count == 1 ? chosen[0].name : "\(chosen.count) sites") can do…") }
        Task {
            var last: Site?
            for var site in chosen {
                // Reuse the existing entry, so a site connected with an application password switches over
                // in place: its drafts and choices keep pointing at it, and no second copy appears.
                let existing = existingSite(matching: site)
                if let existing { site.id = existing.id }
                if let client = try? services.client(for: site), let caps = try? await client.discoverCapabilities() {
                    site.capabilities = caps
                    site.capabilitiesUpdatedAt = Date()
                }
                upsert(site)
                if let existing, existing.credentialKey != site.credentialKey,
                   !sites.contains(where: { $0.credentialKey == existing.credentialKey }),
                   !wpcomAccounts.contains(where: { $0.credentialKey == existing.credentialKey }) {
                    // The application password isn't used any more; the site can revoke it in its own profile.
                    try? services.credentials.delete(for: existing.credentialKey)
                }
                last = site
            }
            wpcomCandidates = []
            if let last { added(last) } else { withAnimation(Motion.resize) { addSiteState = .idle } }
        }
    }

    // MARK: Upkeep

    func refreshCapabilities(_ site: Site) {
        guard !siteBusy.contains(site.id) else { return }
        siteBusy.insert(site.id)
        Task {
            defer { siteBusy.remove(site.id) }
            do {
                var updated = site
                updated.capabilities = try await services.client(for: site).discoverCapabilities()
                updated.capabilitiesUpdatedAt = Date()
                upsert(updated)
                knownTerms[site.id] = nil
            } catch {
                say("\(site.host): \(describe(error))", isError: true)
            }
        }
    }

    func remove(_ site: Site) {
        sites.removeAll { $0.id == site.id }
        saveSites()
        // A WordPress.com token is shared by every site on that account: keep it while any remain.
        // An account signed in to for the Reader keeps it too, until that account is forgotten.
        if !sites.contains(where: { $0.credentialKey == site.credentialKey }),
           !wpcomAccounts.contains(where: { $0.credentialKey == site.credentialKey }) { try? services.credentials.delete(for: site.credentialKey) }
        if settings.selectedSiteID == site.id { settings.selectedSiteID = sites.first?.id }
        if draft.siteID == site.id {
            if draft.remoteID != nil { draft.remoteID = nil; draft.remoteLink = nil; draft.sync = .local }
            draft.termIDs = [:]
            draft.siteID = sites.first?.id
        }
        if sites.isEmpty { route = .welcome }
    }

    /// Refreshes sites whose details are more than a day old, quietly, at launch.
    func refreshStaleSites() {
        for site in sites where (site.capabilitiesUpdatedAt ?? .distantPast) < Date().addingTimeInterval(-86_400) {
            refreshCapabilities(site)
        }
    }
}
