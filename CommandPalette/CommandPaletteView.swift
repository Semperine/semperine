// Licensed under GPL-3.0. See LICENSE.
//
//  CommandPaletteView.swift
//  Nook
//
//  Created by Maciek Bagiński on 28/07/2025.
//

import AppKit
import SwiftUI
import Garnish
import NookDesign
import NookSettings
import NookTabsCore
import NookWeb
import NookUI

/// What a key does with the typed text, at the trailing edge of the field or a row: a label and a keycap.
private struct PaletteKeyHint: View {
    @Environment(\.nookPrivateSurfaces) private var isPrivate
    let label: String
    let key: String

    var body: some View {
        HStack(spacing: 6) {
            Text(label)
                .font(NookDesign.Font.allo(13, weight: .medium))
                .foregroundStyle(Color.secondary)

            // A soft pill, as Settings' buttons: no outline.
            Text(key)
                .font(NookDesign.Font.allo(11, weight: .semibold))
                .foregroundStyle(Color.secondary)
                .padding(.horizontal, 8)
                .frame(height: 20)
                .background(NookDesign.Surface.fill(private: isPrivate), in: Capsule())
        }
        .allowsHitTesting(false)
    }
}

struct CommandPaletteView: View {
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(CommandPalette.self) private var commandPalette
    @EnvironmentObject var gradientColorManager: GradientColorManager
    @State private var searchManager = SearchManager()
    @Environment(\.nookSettings) var nookSettings

    @FocusState private var isSearchFocused: Bool
    @State private var text: String = ""
    @State private var selectedSuggestionIndex: Int = -1
    @State private var hoveredSuggestionIndex: Int? = nil
    @State private var userTypedText: String = ""
    @State private var isNavigatingSuggestion: Bool = false
    @State private var activeSiteSearch: SiteSearchEntry? = nil
    /// Set by a deletion, so backspacing out of a completion does not bring it straight back.
    @State private var completionSuppressed: Bool = false
    /// Shift held a beat, which moves the highlight to the Look It Up row.
    @State private var shiftHeld: Bool = false
    @State private var shiftHold: Task<Void, Never>?
    /// Read when the palette opens: the answer can reach the Keychain, and rows ask it on every render.
    @State private var lookupAvailable = false
    /// The bookmarks mode's chosen row (⌘B).
    @State private var bookmarkIndex = 0

    private var siteSearchMatch: SiteSearchEntry? {
        guard activeSiteSearch == nil else { return nil }
        return SiteSearchEntry.match(for: text, in: nookSettings.siteSearchEntries)
    }

    /// True while an input method is composing, i.e. the field editor holds marked text.
    ///
    /// SwiftUI delivers `onKeyPress` ahead of the text input context, so without this the
    /// palette eats the keys a CJK input method needs: Return commits a candidate rather
    /// than submitting, and the arrow keys pick candidates rather than moving through
    /// suggestions. Handlers return `.ignored` while this is true so the IME gets them.
    private var isComposing: Bool {
        (NSApp.keyWindow?.firstResponder as? NSTextInputClient)?.hasMarkedText() ?? false
    }

    /// A leading tab, then the row for what was typed, then the rest. Index -1 is the top row,
    /// which Return takes.
    private var visibleSuggestions: [SearchManager.SearchSuggestion] {
        var found = searchManager.suggestions
        if activeSiteSearch != nil {
            found = found.filter {
                if case .search = $0.type { return true }
                return false
            }
        }
        guard let primary = primarySuggestion else { return found }
        let rest = found.filter { row in
            switch row.type {
            case .tab, .history, .remoteTab: return true
            case .url, .search: return row.text.caseInsensitiveCompare(primary.text) != .orderedSame
            }
        }
        // The Look It Up row stands under the typed row as the typed search again; `lookupRowIndex` marks it.
        let others = rest.filter { $0.id != leadTab?.id }
        let typed = lookupRowIndex == nil ? [primary] : [primary, primary]
        return Array(((leadTab.map { [$0] } ?? []) + typed + others).prefix(5))
    }

    /// The open tab that heads the list, so Return switches to it: the first whose host or title
    /// starts with what was typed. None from the URL bar, where Return edits the current tab.
    private var leadTab: SearchManager.SearchSuggestion? {
        guard activeSiteSearch == nil, !commandPalette.shouldNavigateCurrentTab else { return nil }
        return searchManager.suggestions.first {
            guard case .tab(let match) = $0.type else { return false }
            return typedStartsTab(userTypedText, title: match.title, url: match.url)
        }
    }

    /// Where the row for what was typed sits: under a leading tab, else first.
    private var typedRowIndex: Int { leadTab == nil ? 0 : 1 }

    /// What Shift-Return looks up: the highlighted search row, else the typed text when Return
    /// would search it. Nil for an address, a site search, or with Look It Up unavailable.
    private var lookupText: String? {
        guard activeSiteSearch == nil, siteSearchMatch == nil, lookupAvailable else { return nil }
        let row = selectedSuggestionIndex >= 0 && selectedSuggestionIndex < visibleSuggestions.count
            ? visibleSuggestions[selectedSuggestionIndex] : primarySuggestion
        guard let row, case .search = row.type else { return nil }
        let request = row.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return request.isEmpty ? nil : request
    }

    /// The Look It Up row's place, right under the typed row, when Return there would search.
    /// Judged on the typed text, not the field's, so the rows hold still while the arrows move.
    private var lookupRowIndex: Int? {
        guard activeSiteSearch == nil,
              SiteSearchEntry.match(for: userTypedText, in: nookSettings.siteSearchEntries) == nil,
              lookupAvailable,
              let primary = primarySuggestion, case .search = primary.type else { return nil }
        return typedRowIndex + 1
    }

    /// The row drawn selected. With Shift down on the top row or the typed row, that is the Look It Up row.
    private var highlightedIndex: Int {
        if shiftHeld, selectedSuggestionIndex <= typedRowIndex, let lookupRowIndex { return lookupRowIndex }
        return max(selectedSuggestionIndex, 0)
    }

    /// What Return does with what was typed: the completed host, the address, or a search.
    private var primarySuggestion: SearchManager.SearchSuggestion? {
        let typed = userTypedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return nil }
        if let host = completionHost { return SearchManager.SearchSuggestion(text: host, type: .url) }
        return SearchManager.SearchSuggestion(text: typed, type: activeSiteSearch == nil && isLikelyURL(typed) ? .url : .search)
    }

    private static let shiftHoldDelay: Duration = .milliseconds(180)

    /// Arc's command bar: about 680 pt wide, high in the window rather than dead centre.
    let commandPaletteWidth: CGFloat = 680
    let commandPaletteHorizontalPadding: CGFloat = 10
    
    /// The width of the window the palette is in, measured, not read from the key window: a
    /// window that was not key (or another window that was) left it 200 pt wide (2026-12-13).
    @State private var currentWindowWidth: CGFloat = 0
    
    /// Check if the command palette fits in the window
    private var isWindowTooNarrow: Bool {
        let requiredWidth = commandPaletteWidth + (commandPaletteHorizontalPadding * 2)
        return currentWindowWidth <= requiredWidth
    }
    
    /// Caclulate the correct command palette width
    private var effectiveCommandPaletteWidth: CGFloat {
        if isWindowTooNarrow {
            return max(200, currentWindowWidth - (commandPaletteHorizontalPadding * 2))
        } else {
            return commandPaletteWidth
        }
    }

    var body: some View {
        let isVisible = commandPalette.isVisible
        let textFieldColor: Color = text.isEmpty ? .secondary : .primary

        return ZStack {
            Color.clear
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .backgroundDraggable(onClick: {
                    commandPalette.close()
                })

            VStack {
                Spacer()
                HStack {
                    Spacer()
                    VStack {
                        VStack(alignment: .center,spacing: 6) {
                            HStack(spacing: 15) {
                                leadingIcon

                                if let site = activeSiteSearch {
                                    siteChip(site)
                                }

                                ZStack(alignment: .trailing) {
                                    TextField(
                                        commandPalette.showsBookmarks
                                            ? "Search bookmarks"
                                            : activeSiteSearch != nil
                                                ? "Search \(activeSiteSearch!.name)..."
                                                : "Search or enter URL...",
                                        text: $text
                                    )
                                    .textFieldStyle(.plain)
                                    .font(NookDesign.Font.allo(20, weight: .semibold))
                                    .foregroundColor(textFieldColor)
                                    .tint(NookDesign.Surface.accent)
                                    .overlay(alignment: .leading) {
                                        if let suffix = inlineCompletionSuffix {
                                            (Text(text).foregroundColor(.clear) + Text(suffix).foregroundColor(.secondary))
                                                .font(NookDesign.Font.allo(20, weight: .semibold))
                                                .lineLimit(1)
                                                .allowsHitTesting(false)
                                        }
                                    }
                                    .focused($isSearchFocused)
                                    .onKeyPress(.tab) {
                                        if isComposing { return .ignored }
                                        if commandPalette.showsBookmarks { moveBookmark(1); return .handled }
                                        if let match = siteSearchMatch, activeSiteSearch == nil {
                                            activeSiteSearch = match
                                            text = ""
                                            return .handled
                                        }
                                        if acceptInlineCompletion() { return .handled }
                                        // With nothing selected, Tab moves to the first suggestion. It passes the
                                        // Look It Up row, so Tab twice still opens that suggestion.
                                        let firstSuggestion = lookupRowIndex == 1 ? 2 : 1
                                        if selectedSuggestionIndex < 0 && visibleSuggestions.count > firstSuggestion {
                                            navigateSuggestions(direction: 1)
                                            if selectedSuggestionIndex < firstSuggestion { navigateSuggestions(direction: 1) }
                                            return .handled
                                        }
                                        // Tab with a selected suggestion = accept it (same as Enter)
                                        if selectedSuggestionIndex >= 0 && selectedSuggestionIndex < visibleSuggestions.count {
                                            selectRow(selectedSuggestionIndex)
                                            return .handled
                                        }
                                        return .ignored
                                    }
                                    .onKeyPress(keys: [.return]) { press in
                                        if isComposing { return .ignored }
                                        if commandPalette.showsBookmarks { openBookmark(at: bookmarkIndex); return .handled }
                                        // Shift-Return looks a search up. On an address it is Return.
                                        if press.modifiers.contains(.shift), let request = lookupText {
                                            startLookup(request)
                                            return .handled
                                        }
                                        handleReturn()
                                        return .handled
                                    }
                                    .onKeyPress(.rightArrow) {
                                        if isComposing || !caretIsAtEnd { return .ignored }
                                        return acceptInlineCompletion() ? .handled : .ignored
                                    }
                                    .onKeyPress(.upArrow) {
                                        if isComposing { return .ignored }
                                        if commandPalette.showsBookmarks { moveBookmark(-1); return .handled }
                                        navigateSuggestions(direction: -1)
                                        return .handled
                                    }
                                    .onKeyPress(.downArrow) {
                                        if isComposing { return .ignored }
                                        if commandPalette.showsBookmarks { moveBookmark(1); return .handled }
                                        navigateSuggestions(direction: 1)
                                        return .handled
                                    }
                                    .onKeyPress(.escape) {
                                        if isComposing { return .ignored }
                                        if activeSiteSearch != nil {
                                            activeSiteSearch = nil
                                            return .handled
                                        }
                                        commandPalette.close()
                                        return .handled
                                    }
                                    .onKeyPress(keys: [.delete]) { press in
                                        if isComposing { return .ignored }
                                        if press.modifiers.contains(.shift), removeSelectedHistoryRow() { return .handled }
                                        if activeSiteSearch != nil && text.isEmpty {
                                            activeSiteSearch = nil
                                            return .handled
                                        }
                                        return .ignored
                                    }
                                    .onKeyPress(characters: CharacterSet(charactersIn: "\u{7F}")) { press in
                                        if isComposing { return .ignored }
                                        if press.modifiers.contains(.shift), removeSelectedHistoryRow() { return .handled }
                                        if activeSiteSearch != nil && text.isEmpty {
                                            activeSiteSearch = nil
                                            return .handled
                                        }
                                        return .ignored
                                    }
                                    .onChange(of: text) { _, newValue in
                                        if isNavigatingSuggestion {
                                            isNavigatingSuggestion = false
                                            return
                                        }
                                        if commandPalette.showsBookmarks {
                                            userTypedText = newValue
                                            bookmarkIndex = 0
                                            return
                                        }
                                        // Shift for a capital letter is not Shift for the second row until it stays down.
                                        holdShift(NSEvent.modifierFlags.contains(.shift))
                                        completionSuppressed = newValue.count < userTypedText.count
                                        userTypedText = newValue
                                        if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && activeSiteSearch == nil {
                                            searchManager.showOpenTabs()
                                        } else {
                                            // An address, or the page's own address put in the
                                            // field, stays on the Mac: only words go to the
                                            // engine for suggestions, as in the sidebar's bar.
                                            searchManager.searchSuggestions(
                                                for: newValue,
                                                includeWebSuggestions: !isLikelyURL(newValue)
                                                    && newValue != commandPalette.prefilledText
                                            )
                                        }
                                        selectedSuggestionIndex = -1
                                    }
                                    .onModifierKeysChanged(mask: .shift) { _, new in
                                        holdShift(new.contains(.shift))
                                    }

                                    if !commandPalette.showsBookmarks, activeSiteSearch == nil, let match = siteSearchMatch {
                                        PaletteKeyHint(label: "Search \(match.name)", key: "Tab")
                                    }
                                }
                            }
                            // Taller, as Arc's (owner, 2026-12-13: "a bit too vertically short").
                            .padding(.vertical, 14)
                            .padding(.horizontal, 8)

                            // No line under the field, as the address dropdown (owner, 2026-12-13).

                            if commandPalette.showsBookmarks {
                                BookmarkRowsView(
                                    rows: bookmarkRows,
                                    selectedIndex: bookmarkIndex,
                                    hasAny: !allBookmarks.isEmpty,
                                    hoveredIndex: $hoveredSuggestionIndex,
                                    onSelect: openBookmark(at:)
                                )
                            } else if !visibleSuggestions.isEmpty {
                                CommandPaletteSuggestionsListView(
                                    suggestions: visibleSuggestions,
                                    selectedIndex: highlightedIndex,
                                    lookupIndex: lookupRowIndex,
                                    hoveredIndex: $hoveredSuggestionIndex,
                                    onSelect: { index in
                                        selectRow(index)
                                    }
                                )
                            }
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity)
                        .frame(width: effectiveCommandPaletteWidth)
                        // No animation on the suggestions: rows change in place on each keystroke
                        // (owner, 2026-12-12: no fades while typing).
                        .nookFloatingSurface(in: NookDesign.Radius.shape(26))
                        Spacer()
                    }
                    .frame(
                        width: effectiveCommandPaletteWidth,
                        // Room for the field and five rows of 50 pt, so none is cut; the bookmarks
                        // show eight.
                        height: commandPalette.showsBookmarks ? 372 + 3 * 52 : 372
                    )

                    Spacer()
                }
                Spacer()
            }

        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { currentWindowWidth = $0 }
        .allowsHitTesting(isVisible)
        .opacity(isVisible ? 1.0 : 0.0)
        // Hidden, it is out of the Tab order and VoiceOver's reach too, not only out of sight.
        .disabled(!isVisible)
        .accessibilityHidden(!isVisible)
        .onChange(of: commandPalette.isVisible) { _, newVisible in
            if newVisible {
                lookupAvailable = false
                searchManager.setTabs(browserManager.tabs, window: windowState)
                searchManager.setHistoryManager(browserManager.historyManager)
                searchManager.setRemoteTabs { [weak browserManager] in
                    guard let devices = browserManager?.tabs.syncEngine?.otherDevices else { return [] }
                    return devices.flatMap { device in
                        device.tabs.map {
                            SearchManager.RemoteTabMatch(url: $0.url, title: $0.title, deviceName: device.name)
                        }
                    }
                }
                searchManager.updateSpaceContext()

                text = commandPalette.prefilledText
                userTypedText = commandPalette.prefilledText
                // A Shift let go while another app was in front never reported its release.
                shiftHeld = NSEvent.modifierFlags.contains(.shift)
                bookmarkIndex = 0
                if commandPalette.showsBookmarks {
                    searchManager.clearSuggestions()
                } else if commandPalette.prefilledText.isEmpty {
                    searchManager.showOpenTabs()
                }

                DispatchQueue.main.async {
                    isSearchFocused = true
                    DispatchQueue.main.async {
                        NSApplication.shared.sendAction(
                            #selector(NSText.selectAll(_:)),
                            to: nil,
                            from: nil
                        )
                    }
                }
            } else {
                isSearchFocused = false
                searchManager.clearSuggestions()
                text = ""
                userTypedText = ""
                activeSiteSearch = nil
                selectedSuggestionIndex = -1
            }
        }
        .onChange(of: windowState.spaceID) { _, _ in
            if commandPalette.isVisible {
                searchManager.updateSpaceContext()
                searchManager.clearSuggestions()
            }
        }
        .onChange(of: searchManager.suggestions.count) { _, _ in
            let count = visibleSuggestions.count
            if count == 0 {
                selectedSuggestionIndex = -1
            } else if selectedSuggestionIndex >= count {
                // Never onto the Look It Up row, where Return would start a lookup nobody chose.
                selectedSuggestionIndex = count - 1 == lookupRowIndex ? -1 : count - 1
            }
        }
        .onChange(of: commandPalette.prefilledText) { _, newValue in
            if isVisible {
                text = newValue
                userTypedText = newValue
                DispatchQueue.main.async {
                    isSearchFocused = true
                }
            }
        }
    }

    private func siteChip(_ site: SiteSearchEntry) -> some View {
        let ink: Color = Garnish.contrastingShade(of: site.color, targetRatio: 4.5, blendStyle: .strong) ?? .white
        return Text(site.name)
            .font(NookDesign.Font.label)
            .foregroundStyle(ink)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(site.color)
            .clipShape(Capsule())
    }

    /// Changes with the typing, so it swaps at once with no transition.
    private var leadingIcon: some View {
        Image(systemName: leadingIconName)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(width: 20)
    }

    // MARK: - Suggestions List Subview
    private struct CommandPaletteSuggestionsListView: View {
        @Environment(\.nookPrivateSurfaces) private var isPrivate
        let suggestions: [SearchManager.SearchSuggestion]
        let selectedIndex: Int
        /// The row that is Look It Up for the typed text, when there is one.
        let lookupIndex: Int?
        @Binding var hoveredIndex: Int?
        let onSelect: (Int) -> Void

        var body: some View {
            LazyVStack(spacing: 2) {
                ForEach(suggestions.indices, id: \.self) { index in
                    let suggestion = suggestions[index]
                    let isHovered = hoveredIndex == index
                    // Rows keep the text roles on a neutral fill, so the chosen row reads on any accent.
                    // A row's hint (Switch to Tab) shows only on the row the arrows chose, the one
                    // Return acts on; the pointer passing over a row lights it and nothing more
                    // (owner, 2026-12-14: nothing appears just by hovering).
                    row(for: suggestion, isSelected: selectedIndex == index, isLookup: index == lookupIndex)
                        // 50 pt rows with the rounder plate History and Bookmarks use.
                        .padding(.horizontal, 12)
                        .frame(height: 50)
                        .background(
                            selectedIndex == index
                                ? NookDesign.Surface.fillPressed(private: isPrivate)
                                : isHovered
                                    ? NookDesign.Surface.fill(private: isPrivate)
                                    : .clear
                        )
                        .clipShape(NookDesign.Radius.shape(NookDesign.Radius.lg))
                        .font(NookDesign.Tab.font)
                        .foregroundStyle(.primary)
                        .contentShape(NookDesign.Radius.shape(NookDesign.Radius.lg))
                        // Instant, as the typing is (owner, 2026-12-13: "still not really doing
                        // instant transitions").
                        .onHoverTracking { hovering in
                            if hovering {
                                hoveredIndex = index
                            } else if hoveredIndex == index {
                                hoveredIndex = nil
                            }
                        }
                        .onTapGesture { onSelect(index) }
                        // One element per row for VoiceOver, a button that says which row the
                        // arrow keys have chosen.
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(selectedIndex == index ? [.isButton, .isSelected] : .isButton)
                        .accessibilityAction { onSelect(index) }
                }
            }
        }

        @ViewBuilder
        private func row(
            for suggestion: SearchManager.SearchSuggestion,
            isSelected: Bool,
            isLookup: Bool
        ) -> some View {
            switch suggestion.type {
            case .search where isLookup:
                HStack(spacing: NookDesign.Spacing.md) {
                    GenericSuggestionItem(
                        icon: Image(systemName: "sparkle.magnifyingglass"),
                        text: suggestion.text,
                        isSelected: isSelected
                    )
                    PaletteKeyHint(label: "Look It Up", key: "⇧⏎")
                }
            case .tab(let tab):
                TabSuggestionItem(tab: tab, isSelected: isSelected)
            case .remoteTab(let remote):
                RemoteTabSuggestionItem(tab: remote, isSelected: isSelected)
            case .history(let entry):
                HistorySuggestionItem(entry: entry, isSelected: isSelected)
            case .url:
                GenericSuggestionItem(
                    icon: Image(systemName: "link"),
                    text: suggestion.text,
                    isSelected: isSelected
                )
            case .search:
                GenericSuggestionItem(
                    icon: Image(systemName: "magnifyingglass"),
                    text: suggestion.text,
                    isSelected: isSelected
                )
            }
        }
    }

    // MARK: - Bookmarks (⌘B)

    /// Every bookmark in the window's space, folders' too, in the list's order, with the folder
    /// each sits in.
    private var allBookmarks: [(item: Item, folder: String?)] {
        let tabs = browserManager.tabs
        guard let root = tabs.bookmarksParent(in: windowState) else { return [] }
        var found: [(item: Item, folder: String?)] = []
        func walk(_ parent: Parent, folder: String?) {
            for item in tabs.children(of: parent) {
                if item.isFolder {
                    walk(.folder(itemID: item.id), folder: item.displayTitle)
                } else if item.url != nil {
                    found.append((item, folder))
                }
            }
        }
        walk(root, folder: nil)
        return found
    }

    /// The bookmarks whose title, address or folder hold every typed word, eight at most.
    private var bookmarkRows: [(item: Item, folder: String?)] {
        let words = userTypedText.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        let matches = words.isEmpty ? allBookmarks : allBookmarks.filter { row in
            let haystack = [row.item.displayTitle, row.item.url?.absoluteString ?? "", row.folder ?? ""]
                .joined(separator: " ").lowercased()
            return words.allSatisfy(haystack.contains)
        }
        return Array(matches.prefix(8))
    }

    private func moveBookmark(_ step: Int) {
        let count = bookmarkRows.count
        guard count > 0 else { return }
        bookmarkIndex = min(max(bookmarkIndex + step, 0), count - 1)
    }

    /// Opens the bookmark in a new tab, as everywhere else.
    private func openBookmark(at index: Int) {
        let rows = bookmarkRows
        guard rows.indices.contains(index) else { return }
        browserManager.tabs.openBookmark(rows[index].item.id, in: windowState)
        text = ""
        commandPalette.close()
    }

    /// The palette's rows for bookmarks: favicon, title, then the folder or the site.
    private struct BookmarkRowsView: View {
        @Environment(\.nookPrivateSurfaces) private var isPrivate
        let rows: [(item: Item, folder: String?)]
        let selectedIndex: Int
        let hasAny: Bool
        @Binding var hoveredIndex: Int?
        let onSelect: (Int) -> Void

        var body: some View {
            if rows.isEmpty {
                Text(hasAny ? "No bookmarks match." : "No bookmarks yet. ⇧⌘B saves the page you are on.")
                    .font(NookDesign.Tab.font)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .frame(height: 50)
            } else {
                LazyVStack(spacing: 2) {
                    ForEach(rows.indices, id: \.self) { index in
                        let row = rows[index]
                        BookmarkPaletteRow(item: row.item, folder: row.folder)
                            .padding(.horizontal, 12)
                            .frame(height: 50)
                            .background(
                                selectedIndex == index
                                    ? NookDesign.Surface.fillPressed(private: isPrivate)
                                    : hoveredIndex == index ? NookDesign.Surface.fill(private: isPrivate) : .clear
                            )
                            .clipShape(NookDesign.Radius.shape(NookDesign.Radius.lg))
                            .contentShape(NookDesign.Radius.shape(NookDesign.Radius.lg))
                            .onHoverTracking { hovering in
                                if hovering {
                                    hoveredIndex = index
                                } else if hoveredIndex == index {
                                    hoveredIndex = nil
                                }
                            }
                            .onTapGesture { onSelect(index) }
                            .accessibilityElement(children: .combine)
                            .accessibilityAddTraits(selectedIndex == index ? [.isButton, .isSelected] : .isButton)
                            .accessibilityAction { onSelect(index) }
                    }
                }
            }
        }
    }

    private struct BookmarkPaletteRow: View {
        let item: Item
        let folder: String?
        @State private var favicon: SwiftUI.Image?

        var body: some View {
            PaletteRow(title: item.displayTitle, detail: folder ?? paletteHost(item.url)) {
                (favicon ?? Image(systemName: "globe"))
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.secondary)
                    .frame(width: 16, height: 16)
            }
            .task(id: item.url) {
                favicon = nil
                // Cache only, as History's rows: a row shown for one keystroke fetches nothing.
                guard let url = item.url, url.scheme == "http" || url.scheme == "https",
                      let key = FaviconCache.key(for: url) else { return }
                let image = await FaviconCache.shared.cachedImage(for: key)
                if !Task.isCancelled { favicon = image.map(SwiftUI.Image.init(nsImage:)) }
            }
        }
    }

    private func handleReturn() {
        if let site = activeSiteSearch {
            let query: String
            if selectedSuggestionIndex >= 0 && selectedSuggestionIndex < visibleSuggestions.count {
                query = visibleSuggestions[selectedSuggestionIndex].text
            } else {
                query = text
            }
            guard !query.isEmpty else { return }
            let navigateURL: String
            if let url = site.searchURL(for: query) {
                navigateURL = url.absoluteString
            } else {
                // Fallback: search on the site's domain directly
                navigateURL = "https://\(site.domain)/search?q=\(query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query)"
            }
            if let url = URL(string: navigateURL) {
                open(url)
            }
            text = ""
            activeSiteSearch = nil
            selectedSuggestionIndex = -1
            commandPalette.close()
            return
        }

        if selectedSuggestionIndex >= 0
            && selectedSuggestionIndex < visibleSuggestions.count
        {
            selectRow(selectedSuggestionIndex)
        } else if !visibleSuggestions.isEmpty {
            // The top row: a leading tab, what was typed, or with nothing typed the most recent tab.
            selectRow(0)
        }
    }

    /// Return, Tab or a click on a row: the Look It Up row starts a lookup, any other opens.
    private func selectRow(_ index: Int) {
        guard visibleSuggestions.indices.contains(index) else { return }
        let suggestion = visibleSuggestions[index]
        if index == lookupRowIndex {
            startLookup(suggestion.text)
        } else {
            selectSuggestion(suggestion)
        }
    }

    /// Draws the Look It Up row selected once Shift has stayed down a beat, so a capital does not flash it.
    private func holdShift(_ down: Bool) {
        shiftHold?.cancel()
        shiftHeld = false
        guard down else { return }
        shiftHold = Task { @MainActor in
            try? await Task.sleep(for: Self.shiftHoldDelay)
            if !Task.isCancelled { shiftHeld = true }
        }
    }

    private func startLookup(_ request: String) {
        text = ""
        selectedSuggestionIndex = -1
        commandPalette.close()
    }

    private func selectSuggestion(_ suggestion: SearchManager.SearchSuggestion)
    {
        switch suggestion.type {
        case .tab(let match):
            browserManager.tabs.select(match.itemID, in: windowState)
        case .remoteTab(let remote):
            open(remote.url)
        case .history(let historyEntry):
            open(historyEntry.url)
        case .url, .search:
            // A page another window holds is not navigated from here; the text opens a new tab.
            if commandPalette.shouldNavigateCurrentTab, let session = browserManager.tabs.controllableSession(in: windowState) {
                session.navigate(to: suggestion.text)
            } else {
                // Normalize the URL/search query first, then create the tab with
                // the correct URL so the webview loads it directly without a race.
                let template = browserManager.nookSettings?.resolvedSearchEngineTemplate ?? SearchProvider.google.queryTemplate
                let resolved = normalizeURL(suggestion.text, queryTemplate: template)
                if let url = URL(string: resolved) { openInNewTab(url) }
            }
        }

        text = ""
        activeSiteSearch = nil
        selectedSuggestionIndex = -1
        commandPalette.close()
    }

    /// Loads `url` in the selected page when the palette was opened to navigate it, else in a new tab.
    private func open(_ url: URL) {
        let navigateCurrent = commandPalette.shouldNavigateCurrentTab && windowState.selectedItemID != nil
        if navigateCurrent {
            browserManager.tabs.open(url: url, in: windowState, placement: .replaceCurrent)
        } else {
            openInNewTab(url)
        }
    }

    /// A new tab, unless the page is one of the bookmarks: then its row at the sidebar's top,
    /// so the page is where it is kept and not a second copy among the tabs (owner, 2026-12-18:
    /// "I went to a site and I didn't know it was in my bookmarks and I could not find where
    /// the tab was").
    private func openInNewTab(_ url: URL) {
        let tabs = browserManager.tabs
        guard !windowState.isIncognito, let mark = tabs.bookmark(for: url, in: windowState) else {
            tabs.open(url: url, in: windowState, placement: .newTab)
            return
        }
        // The tab already on it, or a new one.
        tabs.openBookmark(mark.id, in: windowState)
    }

    /// Makes the inline completion the field's text. False when none is showing.
    private func acceptInlineCompletion() -> Bool {
        guard let host = autofillTarget else { return false }
        text = host
        return true
    }

    private var caretIsAtEnd: Bool {
        guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView else { return true }
        return editor.selectedRange().location >= (editor.string as NSString).length
    }

    private func navigateSuggestions(direction: Int) {
        let maxIndex = visibleSuggestions.count - 1

        // Row 0 is the Return row, which index -1 already stands for.
        if direction > 0 {
            guard maxIndex >= 1 else { return }
            selectedSuggestionIndex = min(max(selectedSuggestionIndex, 0) + 1, maxIndex)
        } else {
            selectedSuggestionIndex = selectedSuggestionIndex <= 1 ? -1 : selectedSuggestionIndex - 1
        }

        // The field shows the selected row, and keeps the typed text on the Return and Look It Up rows.
        let shown = selectedSuggestionIndex >= 0 && selectedSuggestionIndex < visibleSuggestions.count
            && selectedSuggestionIndex != lookupRowIndex
            ? displayTextForSuggestion(visibleSuggestions[selectedSuggestionIndex]) : userTypedText
        // onChange clears the flag, and it runs only when the text changes.
        guard shown != text else { return }
        isNavigatingSuggestion = true
        text = shown
    }

    private func stripScheme(_ urlString: String) -> String {
        for prefix in ["https://", "http://"] {
            if urlString.hasPrefix(prefix) {
                return String(urlString.dropFirst(prefix.count))
            }
        }
        return urlString
    }

    private func displayTextForSuggestion(_ suggestion: SearchManager.SearchSuggestion) -> String {
        switch suggestion.type {
        case .tab(let tab):
            return stripScheme(tab.url.absoluteString)
        case .remoteTab(let remote):
            return stripScheme(remote.url.absoluteString)
        case .history(let entry):
            return stripScheme(entry.url.absoluteString)
        case .url, .search:
            return suggestion.text
        }
    }

    /// Globe once Return would navigate, which includes the case where only the inline
    /// completion makes it a URL.
    private var leadingIconName: String {
        if commandPalette.showsBookmarks { return "bookmark" }
        guard activeSiteSearch == nil else { return "magnifyingglass" }
        return isLikelyURL(text) || autofillTarget != nil ? "globe" : "magnifyingglass"
    }

    /// Host that what was typed completes to, while it still prefixes it.
    private var completionHost: String? {
        // No completion under a leading tab: Return switches to the tab.
        guard activeSiteSearch == nil, leadTab == nil,
              !completionSuppressed,
              !userTypedText.isEmpty,
              let host = searchManager.autofillHost,
              host.count > userTypedText.count,
              host.lowercased().hasPrefix(userTypedText.lowercased()) else { return nil }
        return host
    }

    /// The completion shown in the field. Nil while a suggestion is selected by hand, since the
    /// field then holds that row's text instead.
    private var autofillTarget: String? {
        guard selectedSuggestionIndex == -1, text == userTypedText else { return nil }
        return completionHost
    }

    /// Shift-Delete on a history row forgets that page and puts the typed text back.
    private func removeSelectedHistoryRow() -> Bool {
        guard selectedSuggestionIndex >= 0, selectedSuggestionIndex < visibleSuggestions.count,
              case .history(let entry) = visibleSuggestions[selectedSuggestionIndex].type else { return false }
        browserManager.historyManager.deleteHistoryEntry(entry.id)
        selectedSuggestionIndex = -1
        text = userTypedText
        searchManager.searchSuggestions(for: userTypedText)
        return true
    }

    private var inlineCompletionSuffix: String? {
        autofillTarget.map { String($0.dropFirst(text.count)) }
    }
}
