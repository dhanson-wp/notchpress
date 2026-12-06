import NPCore
import SwiftUI

/// Publishing options. Each group appears only when the site supports it.
struct OptionsPanel: View {
    @Bindable var store: AppStore

    private var caps: SiteCapabilities { store.site?.capabilities ?? .init() }
    private var extraTaxonomies: [TaxonomyInfo] { caps.taxonomies.filter { $0.slug != "post_tag" && $0.slug != "category" && $0.slug != "post_format" } }
    private var scheduleDate: Binding<Date> {
        Binding {
            if case .schedule(let date) = store.draft.intent { date } else { Self.nextHour() }
        } set: { store.draft.intent = .schedule($0) }
    }
    @State private var showCustomFields = false
    private var isScheduled: Bool { if case .schedule = store.draft.intent { true } else { false } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
                group("When", symbol: "calendar") {
                    HStack(spacing: 6) {
                        quick("Now", active: store.draft.intent == .publish) { store.draft.intent = .publish }
                        quick("In an hour", active: false) { store.draft.intent = .schedule(Date().addingTimeInterval(3600)) }
                        quick("Tomorrow 9 AM", active: false) { store.draft.intent = .schedule(Self.tomorrow(hour: 9)) }
                        quick("Pick a time", active: isScheduled) { if !isScheduled { store.draft.intent = .schedule(Self.nextHour()) } }
                    }
                    if isScheduled {
                        HStack {
                            DatePicker("", selection: scheduleDate, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                                .datePickerStyle(.compact)
                                .labelsHidden()
                                .colorScheme(.dark)
                            Spacer()
                            Text(Self.relative(scheduleDate.wrappedValue)).font(Theme.caption).foregroundStyle(Theme.textTertiary)
                        }
                        .transition(.notchSwap)
                    }
                    ToggleRow(title: "Stick to the top of the blog", isOn: $store.draft.sticky)
                }

                if caps.hasJetpackSocial {
                    group("Jetpack Social", symbol: "megaphone") {
                        ToggleRow(title: "Share when published", isOn: $store.draft.social.enabled)
                        if store.draft.social.enabled {
                            if !caps.socialConnections.isEmpty {
                                FlowLayout(spacing: 6) {
                                    ForEach(caps.socialConnections) { connection in
                                        let on = !store.draft.social.skippedConnectionIDs.contains(connection.id)
                                        Button {
                                            if on { store.draft.social.skippedConnectionIDs.insert(connection.id) }
                                            else { store.draft.social.skippedConnectionIDs.remove(connection.id) }
                                        } label: {
                                            Chip(text: "\(connection.service.capitalized) · \(connection.displayName)", symbol: on ? "checkmark" : "minus",
                                                 tint: on ? Theme.text : Theme.textTertiary)
                                        }
                                        .buttonStyle(PressableStyle(scale: 0.95))
                                    }
                                }
                            }
                            field("Message", placeholder: "Leave empty to use the post", text: $store.draft.social.message)
                        }
                    }
                }

                if caps.hasNewsletter {
                    group("Newsletter", symbol: "envelope") {
                        ToggleRow(title: "Email this post to subscribers", isOn: $store.draft.newsletter.sendEmail)
                        HStack {
                            Text("Who can read it").font(Theme.font(13)).foregroundStyle(Theme.text)
                            Spacer()
                            Picker("", selection: $store.draft.newsletter.access) {
                                Text("Everyone").tag(NewsletterAccess.everybody)
                                Text("Subscribers").tag(NewsletterAccess.subscribers)
                                Text("Paid subscribers").tag(NewsletterAccess.paidSubscribers)
                            }
                            .labelsHidden().pickerStyle(.menu).fixedSize().colorScheme(.dark)
                        }
                    }
                }

                if caps.hasActivityPub {
                    group("Fediverse", symbol: "globe") {
                        field("Content warning", placeholder: "None", text: $store.draft.activityPub.contentWarning)
                        HStack {
                            Text("Visibility").font(Theme.font(13)).foregroundStyle(Theme.text)
                            Spacer()
                            Picker("", selection: $store.draft.activityPub.visibility) {
                                Text("Public").tag(ActivityPubOptions.Visibility.public)
                                Text("Quiet public").tag(ActivityPubOptions.Visibility.quietPublic)
                                Text("Don't federate").tag(ActivityPubOptions.Visibility.local)
                            }
                            .labelsHidden().pickerStyle(.menu).fixedSize().colorScheme(.dark)
                        }
                    }
                }

                if !extraTaxonomies.isEmpty {
                    group("More", symbol: "tag") {
                        ForEach(extraTaxonomies) { taxonomy in
                            HStack(alignment: .top) {
                                Text(taxonomy.name).font(Theme.font(13)).foregroundStyle(Theme.text).frame(width: 88, alignment: .leading).padding(.top, 3)
                                if taxonomy.hierarchical {
                                    TermMenu(store: store, taxonomy: taxonomy, symbol: "tag")
                                } else {
                                    TermTokens(store: store, taxonomy: taxonomy, symbol: "mappin", placeholder: "Add")
                                }
                                Spacer(minLength: 0)
                            }
                        }
                    }
                }

                if store.draft.format == .standard || !store.draft.excerpt.isEmpty {
                    group("Excerpt", symbol: "text.quote") {
                        field(nil, placeholder: "A short summary", text: $store.draft.excerpt)
                    }
                }

                if caps.hasJetpackSEO {
                    group("Search", symbol: "magnifyingglass") {
                        field("Title", placeholder: "Same as the post", text: $store.draft.seoTitle)
                        field("Description", placeholder: "Shown in search results", text: $store.draft.seoDescription)
                    }
                }

            if !customFields.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Button { withAnimation(Motion.resize) { showCustomFields.toggle() } } label: {
                        HStack(spacing: 6) {
                            Label("Custom fields", systemImage: "curlybraces").font(Theme.font(11, .semibold)).foregroundStyle(Theme.textTertiary)
                            Text("\(customFields.count)").font(Theme.font(11)).foregroundStyle(Theme.textTertiary)
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.textTertiary)
                                .rotationEffect(.degrees(showCustomFields ? 90 : 0))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle(scale: 0.99))
                    .accessibilityLabel("Custom fields, \(customFields.count)")
                    if showCustomFields {
                        ForEach(customFields) { meta in MetaRow(store: store, field: meta) }
                            .transition(.notchSwap)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.fill.opacity(0.7), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }

    /// Fields a person might fill in. Keys that plugins keep for their own bookkeeping are left out:
    /// they start with an underscore, or belong to a plugin whose settings NotchPress already shows.
    private var customFields: [MetaField] {
        let internalPrefixes = ["_", "jetpack_", "activitypub_", "webmentions_", "wpcom_", "footnotes", "advanced_seo", "_wp"]
        return caps.metaFields.filter { field in
            [.string, .boolean, .integer, .number].contains(field.kind) && !internalPrefixes.contains { field.key.hasPrefix($0) }
        }
    }

    private func group<Content: View>(_ title: String, symbol: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol).font(Theme.font(11, .semibold)).foregroundStyle(Theme.textTertiary)
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.fill.opacity(0.7), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func quick(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button { withAnimation(Motion.resize) { action() } } label: {
            Text(title).font(Theme.font(12, .medium))
                .foregroundStyle(active ? .white : Theme.textSecondary)
                .padding(.horizontal, 10).frame(height: 24)
                .background(active ? Theme.accent : Theme.fill, in: Capsule())
        }
        .buttonStyle(PressableStyle(scale: 0.95))
    }

    private func field(_ title: String?, placeholder: String, text: Binding<String>) -> some View {
        HStack(spacing: 8) {
            if let title { Text(title).font(Theme.font(13)).foregroundStyle(Theme.text).frame(width: 88, alignment: .leading) }
            NotchField(placeholder: placeholder, text: text, font: Theme.font(13))
        }
    }

    static func nextHour() -> Date {
        let cal = Calendar.current
        let next = cal.date(byAdding: .hour, value: 1, to: Date()) ?? Date()
        return cal.date(from: cal.dateComponents([.year, .month, .day, .hour], from: next)) ?? next
    }

    static func tomorrow(hour: Int) -> Date {
        let cal = Calendar.current
        let day = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: Date())) ?? Date()
        return cal.date(byAdding: .hour, value: hour, to: day) ?? day
    }

    static func relative(_ date: Date) -> String {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        return f.localizedString(for: date, relativeTo: Date())
    }
}

private struct MetaRow: View {
    @Bindable var store: AppStore
    var field: MetaField

    var body: some View {
        switch field.kind {
        case .boolean:
            ToggleRow(title: field.title ?? field.key, isOn: Binding {
                store.draft.meta[field.key]?.boolValue ?? false
            } set: { store.draft.meta[field.key] = .bool($0) })
        default:
            HStack(spacing: 8) {
                Text(field.title ?? field.key).font(Theme.font(13)).foregroundStyle(Theme.text).lineLimit(1).frame(width: 120, alignment: .leading)
                NotchField(placeholder: "Empty", text: Binding {
                    switch store.draft.meta[field.key] {
                    case .string(let s): s
                    case .number(let n): n.rounded() == n ? String(Int(n)) : String(n)
                    default: ""
                    }
                } set: { new in
                    if new.isEmpty { store.draft.meta[field.key] = nil }
                    else if field.kind == .string { store.draft.meta[field.key] = .string(new) }
                    else if let n = Double(new) { store.draft.meta[field.key] = .number(n) }
                }, font: Theme.font(13))
            }
        }
    }
}
