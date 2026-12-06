import NPCore
import SwiftUI

/// Tags and categories under the editor. Flat taxonomies take typed names with autocomplete;
/// hierarchical ones offer a menu of what the site already has.
struct TermsBar: View {
    @Bindable var store: AppStore

    private var taxonomies: [TaxonomyInfo] { store.site?.capabilities.taxonomies ?? [] }
    private var tags: TaxonomyInfo? { taxonomies.first { $0.slug == "post_tag" } }
    private var categories: TaxonomyInfo? { taxonomies.first { $0.slug == "category" } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                if let categories {
                    TermMenu(store: store, taxonomy: categories, symbol: "folder")
                }
                if let tags {
                    TermTokens(store: store, taxonomy: tags, symbol: "number", placeholder: "Add tags")
                }
            }
            if !store.aiTagIdeas.isEmpty, let tags {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.textTertiary)
                    FlowLayout(spacing: 6) {
                        ForEach(store.aiTagIdeas, id: \.self) { idea in
                            Button {
                                store.addTermName(idea, to: tags)
                                withAnimation(Motion.resize) { store.aiTagIdeas.removeAll { $0 == idea } }
                            } label: { Chip(text: idea, symbol: "plus", tint: Theme.accentBright) }
                            .buttonStyle(PressableStyle(scale: 0.94))
                        }
                    }
                }
                .transition(.notchSwap)
            }
        }
    }
}

/// Multi-select menu for a hierarchical taxonomy such as categories.
struct TermMenu: View {
    @Bindable var store: AppStore
    var taxonomy: TaxonomyInfo
    var symbol: String

    @State private var adding = false
    @State private var input = ""
    @FocusState private var focused: Bool

    private var selected: [Int] { store.draft.termIDs[taxonomy.slug] ?? [] }
    private var known: [Term] { store.site.flatMap { store.knownTerms[$0.id]?[taxonomy.slug] } ?? [] }
    /// New ones typed here. They're created on the site when the post is sent.
    private var pending: [String] { store.draft.termNames[taxonomy.slug] ?? [] }

    var body: some View {
        FlowLayout(spacing: 6) {
            menu
            ForEach(pending, id: \.self) { name in
                Chip(text: name, symbol: "plus", tint: Theme.text) {
                    var list = pending
                    list.removeAll { $0 == name }
                    withAnimation(Motion.resize) { store.draft.termNames[taxonomy.slug] = list.isEmpty ? nil : list }
                }
                .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
            if adding {
                TextField("", text: $input, prompt: Text("New \(singular)").foregroundStyle(Theme.textTertiary))
                    .textFieldStyle(.plain)
                    .font(Theme.font(12, .medium))
                    .foregroundStyle(Theme.text)
                    .focused($focused)
                    .frame(width: 130)
                    .padding(.horizontal, 9)
                    .frame(height: 24)
                    .background(Theme.fillHover, in: Capsule())
                    .onSubmit(commit)
                    .onExitCommand { withAnimation(Motion.resize) { adding = false; input = "" } }
                    .onAppear { focused = true }
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
        }
        .animation(Motion.resize, value: pending)
        .onAppear { store.loadTerms(taxonomy) }
        .onChange(of: store.site?.id) { _, _ in store.loadTerms(taxonomy) }
    }

    private var singular: String {
        let name = taxonomy.name.lowercased()
        if name.hasSuffix("ies") { return String(name.dropLast(3)) + "y" }
        return name.hasSuffix("s") ? String(name.dropLast()) : name
    }

    private func commit() {
        let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        input = ""
        guard !name.isEmpty else { withAnimation(Motion.resize) { adding = false }; return }
        // Typing the name of one that exists just selects it.
        if let match = known.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            if !selected.contains(match.id) { toggle(match.id) }
        } else {
            store.addTermName(name, to: taxonomy)
        }
        withAnimation(Motion.resize) { adding = false }
    }

    private var menu: some View {
        Menu {
            if known.isEmpty {
                Text(store.site.map { store.termsLoading.contains("\($0.id)/\(taxonomy.slug)") } == true ? "Loading…" : "Nothing here yet")
            }
            ForEach(known) { term in
                Button { toggle(term.id) } label: {
                    if selected.contains(term.id) { Label(term.name, systemImage: "checkmark") } else { Text(term.name) }
                }
            }
            Divider()
            Button("Add new \(singular)…") { withAnimation(Motion.resize) { adding = true } }
        } label: {
            Chip(text: label, symbol: symbol, tint: selected.isEmpty ? Theme.textSecondary : Theme.text)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(taxonomy.name)
        .accessibilityLabel(taxonomy.name)
    }

    private var label: String {
        let names = known.filter { selected.contains($0.id) }.map(\.name)
        if names.isEmpty { return selected.isEmpty ? taxonomy.name : "\(selected.count) selected" }
        return names.count > 2 ? "\(names[0]) +\(names.count - 1)" : names.joined(separator: ", ")
    }

    private func toggle(_ id: Int) {
        var ids = selected
        if let i = ids.firstIndex(of: id) { ids.remove(at: i) } else { ids.append(id) }
        store.draft.termIDs[taxonomy.slug] = ids.isEmpty ? nil : ids
    }
}

/// Token field for a flat taxonomy such as tags.
struct TermTokens: View {
    @Bindable var store: AppStore
    var taxonomy: TaxonomyInfo
    var symbol: String
    var placeholder: String
    @State private var input = ""
    @FocusState private var focused: Bool

    private var names: [String] { store.draft.termNames[taxonomy.slug] ?? [] }
    private var suggestions: [String] {
        let query = input.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty, let site = store.site else { return [] }
        let taken = Set(names.map { $0.lowercased() })
        return (store.knownTerms[site.id]?[taxonomy.slug] ?? [])
            .map(\.name)
            .filter { $0.lowercased().hasPrefix(query) && !taken.contains($0.lowercased()) }
            .prefix(4).map { $0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            FlowLayout(spacing: 6) {
                ForEach(names, id: \.self) { name in
                    Chip(text: name, symbol: symbol) { remove(name) }
                        .transition(.scale(scale: 0.85).combined(with: .opacity))
                }
                HStack(spacing: 4) {
                    if names.isEmpty { Image(systemName: symbol).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(Theme.textTertiary) }
                    TextField("", text: $input, prompt: Text(names.isEmpty ? placeholder : "Add").foregroundStyle(Theme.textTertiary))
                        .textFieldStyle(.plain)
                        .font(Theme.font(12, .medium))
                        .foregroundStyle(Theme.text)
                        .focused($focused)
                        .frame(width: max(64, CGFloat(input.count) * 7.5 + 24))
                        .onSubmit { commit(input) }
                        .onChange(of: input) { _, new in
                            if new.hasSuffix(",") { commit(String(new.dropLast())) }
                            else if !new.isEmpty { store.loadTerms(taxonomy, search: new) }
                        }
                }
                .padding(.horizontal, 9)
                .frame(height: 24)
                .background(focused ? Theme.fillHover : Theme.fill, in: Capsule())
            }
            if !suggestions.isEmpty {
                HStack(spacing: 6) {
                    ForEach(suggestions, id: \.self) { s in
                        Button { commit(s) } label: { Chip(text: s, tint: Theme.accentBright) }
                            .buttonStyle(PressableStyle(scale: 0.94))
                    }
                }
                .transition(.notchSwap)
            }
        }
        .animation(Motion.resize, value: names)
        .animation(Motion.resize, value: suggestions)
        .onAppear { store.loadTerms(taxonomy) }
    }

    private func commit(_ raw: String) {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        input = ""
        guard !name.isEmpty else { return }
        store.addTermName(name, to: taxonomy)
    }

    private func remove(_ name: String) {
        var list = names
        list.removeAll { $0 == name }
        store.draft.termNames[taxonomy.slug] = list.isEmpty ? nil : list
    }
}

extension AppStore {
    func addTermName(_ name: String, to taxonomy: TaxonomyInfo) {
        var list = draft.termNames[taxonomy.slug] ?? []
        guard !list.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) else { return }
        list.append(name)
        withAnimation(Motion.resize) { draft.termNames[taxonomy.slug] = list }
    }
}
