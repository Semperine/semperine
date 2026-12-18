// Licensed under GPL-3.0. See LICENSE.
//
//  PanelSuggestions.swift
//  NookiOS
//
//  The results above the bar while typing, laid out as Safari lays them out, over the
//  darkened page. Before anything is typed: the recent searches, with Clear All. While
//  typing: the top hit in a card of its own, then the search engine's suggestions led by
//  what was typed, then history and tabs. A search row's arrow puts its words in the
//  field to go on typing. The list scrolls when there is more than the screen holds.
//

import SwiftUI
import NookDesign
import NookSettings
import NookWeb

struct PanelSuggestions: View {
    @Environment(\.nookPrivateSurfaces) private var isPrivate
    /// What is typed, trimmed. Ignored while the recent searches show.
    let query: String
    let suggestions: [SearchManager.SearchSuggestion]
    /// The page in front, when what is typed matches it.
    let current: Current?
    /// The search engine's id from Settings, to name its section.
    let engineID: String
    /// True before anything is typed: the recent searches show instead of results.
    let showsRecents: Bool
    /// Where each row's icon starts, in line with the field's typed text.
    let rowInset: CGFloat
    let onCurrent: () -> Void
    let onPick: (SearchManager.SearchSuggestion) -> Void
    /// Searches for these words exactly, with no completion added.
    let onSearch: (String) -> Void
    /// Puts these words in the field.
    let onFill: (String) -> Void
    /// A tap on the empty space around the results: typing closes (owner, 2026-12-15).
    var onDismiss: () -> Void = {}

    struct Current {
        let title: String
        let url: URL
        let favicon: Image?
    }

    private let recents = RecentSearches.shared

    private static let rowHeight: CGFloat = NookDesign.Tab.height + NookDesign.Spacing.xs
    private static let tile: CGFloat = 34

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 0) {
                if showsRecents {
                    recentSection
                } else {
                    resultSections
                }
            }
            .padding(.bottom, NookDesign.Spacing.xxxl)
        }
        .scrollIndicators(.hidden)
        // The keyboard stays up: the panel closes with it.
        .scrollDismissesKeyboard(.never)
        // The results fill the screen above the bar, so the cover's own tap never reaches
        // past them: a tap on their empty space closes typing as a tap on the page would. Rows
        // and buttons take their own taps first.
        .contentShape(Rectangle())
        .onTapGesture { onDismiss() }
    }

    // MARK: - Before typing

    @ViewBuilder
    private var recentSection: some View {
        if !recents.items.isEmpty {
            header("Recent Searches") {
                Button("Clear All") {
                    recents.clear()
                }
                .font(NookDesign.Font.bodyRegular)
                .foregroundStyle(.secondary)
                .buttonStyle(.plain)
            }
            ForEach(recents.items, id: \.self) { item in
                searchRow(item, action: { onSearch(item) })
                    .contextMenu {
                        Button("Remove", systemImage: "trash", role: .destructive) {
                            recents.remove(item)
                        }
                    }
            }
        }
    }

    // MARK: - While typing

    /// The rows sorted into Safari's three sections.
    private struct Sections {
        var top: [SearchManager.SearchSuggestion] = []
        var web: [SearchManager.SearchSuggestion] = []
        var local: [SearchManager.SearchSuggestion] = []
    }

    private var sections: Sections {
        var result = Sections()
        let typed = query.lowercased()
        var locals: [SearchManager.SearchSuggestion] = []
        for suggestion in suggestions {
            switch suggestion.type {
            case .search, .url:
                // The typed row is drawn on its own, at the head of the section.
                if suggestion.text.lowercased() != typed { result.web.append(suggestion) }
            case .history(let entry):
                if entry.url != current?.url { locals.append(suggestion) }
            case .tab, .remoteTab:
                locals.append(suggestion)
            }
        }
        // The top hit: the first open tab or visited page whose site or title starts with
        // what is typed. The page in front, when it matches, stands above it.
        if current == nil, let hit = locals.first(where: startsWithQuery) {
            result.top = [hit]
            locals.removeAll { $0.id == hit.id }
        }
        result.local = locals
        return result
    }

    private func startsWithQuery(_ suggestion: SearchManager.SearchSuggestion) -> Bool {
        switch suggestion.type {
        case .tab(let match): typedStartsTab(query, title: match.title, url: match.url)
        case .history(let entry): typedStartsTab(query, title: entry.displayTitle, url: entry.url)
        case .remoteTab(let match): typedStartsTab(query, title: match.title, url: match.url)
        case .search, .url: false
        }
    }

    private var engineName: String {
        SearchProvider(rawValue: engineID)?.displayName ?? "Web"
    }

    @ViewBuilder
    private var resultSections: some View {
        let parts = sections
        if current != nil || !parts.top.isEmpty {
            // The best answer stands out in a card of its own, as Safari's does.
            VStack(spacing: 0) {
                if let current {
                    pageRow(title: current.title, detail: current.url.host(), note: "This Tab", action: onCurrent) {
                        if let favicon = current.favicon {
                            favicon.resizable().scaledToFit()
                                .frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
                                .clipShape(NookDesign.Radius.shape(NookDesign.Radius.xs))
                        } else {
                            Glyph("globe", size: NookDesign.Size.rowGlyph).foregroundStyle(.secondary)
                        }
                    }
                }
                ForEach(parts.top) { localRow($0) }
            }
            // A card a step up from the cover: white in light, raised in dark, the private plate.
            .background(isPrivate ? NookDesign.Surface.privatePlate : NookDesign.Surface.raised,
                        in: RoundedRectangle(cornerRadius: Self.rowHeight / 2, style: .continuous))
            .padding(.trailing, NookDesign.Spacing.sm)
            .padding(.top, NookDesign.Spacing.md)
        }

        // An address with no suggestions is not a search, so its header does not name the engine.
        header(!parts.web.isEmpty ? "\(engineName) Suggestions" : isLikelyURL(query) ? "Go to Site" : "\(engineName) Search")
        // What was typed, as it is: a search, or the address it names.
        if isLikelyURL(query) {
            pageRow(title: query, detail: nil, note: nil, action: { onSearch(query) }) {
                Glyph("globe", size: NookDesign.Size.rowGlyph).foregroundStyle(.secondary)
            }
        } else {
            searchRow(query, action: { onSearch(query) })
        }
        ForEach(parts.web) { suggestion in
            if case .url = suggestion.type {
                pageRow(title: suggestion.text, detail: nil, note: nil, action: { onPick(suggestion) }) {
                    Glyph("globe", size: NookDesign.Size.rowGlyph).foregroundStyle(.secondary)
                }
            } else {
                searchRow(suggestion.text, action: { onPick(suggestion) })
            }
        }

        if !parts.local.isEmpty {
            header("History and Tabs")
            ForEach(parts.local) { localRow($0) }
        }
    }

    @ViewBuilder
    private func localRow(_ suggestion: SearchManager.SearchSuggestion) -> some View {
        switch suggestion.type {
        case .tab(let match):
            pageRow(title: suggestion.text, detail: match.url.host(), note: "Open Tab", action: { onPick(suggestion) }) {
                match.favicon.resizable().scaledToFit()
                    .frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
                    .clipShape(NookDesign.Radius.shape(NookDesign.Radius.xs))
            }
        case .history(let entry):
            pageRow(title: suggestion.text, detail: entry.url.host(), note: nil, action: { onPick(suggestion) }) {
                SiteIcon(url: entry.url, fallback: "clock")
            }
        case .remoteTab(let match):
            pageRow(title: suggestion.text, detail: match.deviceName, note: nil, action: { onPick(suggestion) }) {
                SiteIcon(url: match.url, fallback: "laptopcomputer.and.iphone")
            }
        case .search, .url:
            EmptyView()
        }
    }

    // MARK: - Rows

    private func header<Trailing: View>(_ title: String, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) -> some View {
        HStack {
            Text(title)
                .font(NookDesign.Font.bodyRegular.weight(.medium))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            trailing()
        }
        .padding(.leading, rowInset)
        .padding(.trailing, NookDesign.Spacing.rowPadding)
        .padding(.top, NookDesign.Spacing.xl)
        .padding(.bottom, NookDesign.Spacing.xs)
    }

    /// A search: the glass in a tile, the words, and the arrow that puts them in the field.
    private func searchRow(_ words: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 0) {
            Button(action: action) {
                HStack(spacing: NookDesign.Spacing.lg) {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(NookDesign.Surface.fillPressed(private: isPrivate))
                        .frame(width: Self.tile, height: Self.tile)
                        .overlay {
                            Glyph("magnifyingglass", size: NookDesign.Size.rowGlyph - 2)
                                .foregroundStyle(.secondary)
                        }
                    Text(words)
                        .font(NookDesign.Font.body)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.leading, rowInset)
                .frame(height: Self.rowHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                onFill(words)
            } label: {
                Image(systemName: "arrow.up.left.circle")
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(.tertiary)
                    .frame(width: NookDesign.Size.row, height: Self.rowHeight)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Edit \(words)")
            .padding(.trailing, NookDesign.Spacing.sm)
        }
    }

    /// A page: its icon, its title over its site, and a note at the end.
    private func pageRow<Icon: View>(
        title: String, detail: String?, note: String?, action: @escaping () -> Void, @ViewBuilder icon: () -> Icon
    ) -> some View {
        Button(action: action) {
            HStack(spacing: NookDesign.Spacing.lg) {
                icon()
                    .frame(width: Self.tile, alignment: .center)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title)
                        .font(NookDesign.Font.body)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if let detail {
                        Text(detail)
                            .font(NookDesign.Font.secondary)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if let note {
                    Text(note)
                        .font(NookDesign.Font.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.leading, rowInset)
            .padding(.trailing, NookDesign.Spacing.rowPadding)
            .frame(height: Self.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
