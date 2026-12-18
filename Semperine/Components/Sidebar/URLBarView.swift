// Licensed under GPL-3.0. See LICENSE.
//
//  URLBarView.swift
//  Nook
//
//  Created by Maciek Bagiński on 28/07/2025.
//

import SwiftUI
import AppKit
import NookDesign
import NookWeb
import NookUI
import NookSettings

struct URLBarView: View {
    @Environment(\.nookPrivateSurfaces) private var isPrivate
    @EnvironmentObject var browserManager: BrowserManager
    @EnvironmentObject private var hoverManager: HoverSidebarManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.nookSettings) var nookSettings
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering: Bool = false
    @State private var showCheckmark: Bool = false
    @State private var showSiteSettings = false
    @State private var confirmClearSiteData = false
    @State private var isEditing = false
    @State private var addressText = ""
    @State private var selectedSuggestion: SearchManager.SearchSuggestion?
    @State private var prefilledAddress = ""
    /// The page's own address behind `prefilledAddress`, for Return on an unchanged field.
    @State private var prefilledURL: URL?
    @State private var lastTypedCount = 0
    /// Set by a deletion, so backspacing out of a completion does not bring it straight back.
    @State private var completionSuppressed = false
    @State private var hoveredSuggestionIndex: Int?
    /// Set by ⌘T, New Tab or a new window: Return opens a new tab instead of replacing the page.
    @State private var opensNewTab = false
    @State private var searchManager = SearchManager()
    @FocusState private var addressFocused: Bool
    var isSidebarHovered: Bool

    var body: some View {
        addressPresentation
        .onChange(of: addressText) { _, value in
            guard isEditing else { return }
            completionSuppressed = value.count < lastTypedCount
            lastTypedCount = value.count
            selectedSuggestion = nil
            guard value != prefilledAddress else {
                searchManager.clearSuggestions()
                return
            }
            searchManager.searchSuggestions(for: value, includeWebSuggestions: !isLikelyURL(value))
        }
        .onChange(of: searchManager.suggestions) { _, _ in
            if let selectedSuggestion, !inlineSuggestions.contains(selectedSuggestion) {
                self.selectedSuggestion = nil
            }
        }
        .onChange(of: addressFocused) { _, focused in
            if !focused {
                // Let a suggestion button's click finish before removing its overlay.
                DispatchQueue.main.async {
                    if !addressFocused { cancelEditing() }
                }
            }
        }
        .onChange(of: windowState.selectedItemID) { _, _ in cancelEditing() }
        .onChange(of: windowState.spaceID) { _, _ in cancelEditing() }
        // ⌘T, ⌘L, New Tab and new windows ask to type here, in place.
        .onChange(of: windowState.commandPalette?.addressRequest?.id) { _, _ in takeAddressRequest() }
        .onAppear { takeAddressRequest() }
        .onChange(of: windowState.commandPalette?.isVisible) { _, visible in
            if visible == true { cancelEditing() }
        }
        .onDisappear { cancelEditing() }
        .onHoverTracking { hovering in
            withAnimation(NookDesign.Motion.hover(hovering)) {
                isHovering = hovering
            }
        }
        
    }
    
    @ViewBuilder
    private var addressPresentation: some View {
        let session = browserManager.tabs.selectedSession(in: windowState)
        collapsedAddress(session: session)
        .frame(maxWidth: .infinity, minHeight: controlHeight, maxHeight: controlHeight)
        .overlay(alignment: .bottom) {
            PageLoadingProgressBar(session: session)
        }
        .clipShape(NookDesign.Radius.shape(NookDesign.Radius.md))
        .background {
            NookDesign.Radius.shape(NookDesign.Radius.md)
                // The chosen row's fill, so the field and the selected tab read as one family.
                .fill(NookDesign.Surface.selection(private: windowState.isIncognito).opacity(isHovering ? 0.75 : 1))
        }
        // Report the frame in the window space so we can overlay the mini palette above all content
        .background {
            GeometryReader { proxy in
                Color.clear.preference(
                    key: URLBarFramePreferenceKey.self,
                    value: proxy.frame(in: .named("WindowSpace"))
                )
            }
        }
        // Typing happens in the field itself, at its own size and place; suggestions drop
        // below it at the same width (owner, 2026-12-12: the field grew into a bigger panel).
        .overlay(alignment: .top) {
            if isEditing {
                editingAddressPanel
                    .fixedSize(horizontal: false, vertical: true)
                    .background(AddressOutsideClickRegion(onOutsideClick: cancelEditing))
            }
        }
        .zIndex(isEditing ? 100 : 0)
    }

    private func collapsedAddress(session: PageSession?) -> some View {
        ZStack {
            sidebarAddress(session: session)
        }
    }

    private func sidebarAddress(session: PageSession?) -> some View {
        HStack(spacing: NookDesign.Spacing.sm) {
                // The address edits in place; the global command palette remains separate.
                Group {
                    if session != nil {
                        HStack(spacing: NookDesign.Spacing.xs) {
                            // HTTPS is the norm, so only a page that is not gets a mark.
                            if isInsecure(for: session) {
                                Image(systemName: "lock.open.fill")
                                    .font(.system(size: NookDesign.Size.rowGlyph, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                            // Never cut with an ellipsis: a long address runs on and fades out at
                            // the field's right edge (owner, 2026-12-15: "Dont truncate long urls,
                            // just have it fade into the right side").
                            // Drawn over a line that takes only the room it is given, so the full
                            // address never widens the sidebar.
                            Text(verbatim: " ")
                                .font(NookDesign.Tab.font)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .overlay(alignment: .leading) {
                                    HStack(spacing: 0) {
                                        Text(displayHost(for: session)).foregroundStyle(.primary)
                                        Text(displayPath(for: session)).foregroundStyle(.tertiary)
                                    }
                                    .font(NookDesign.Tab.font)
                                    .lineLimit(1)
                                    .fixedSize()
                                }
                                .clipped()
                            .mask {
                                HStack(spacing: 0) {
                                    Rectangle()
                                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                                        .frame(width: 28)
                                }
                            }
                            // Translated, or filling its ring while translating; a click shows the
                            // original.
                            if let session, session.isTranslated {
                                Button { session.toggleTranslation() } label: {
                                    TranslationMark(session: session, size: 18)
                                }
                                .buttonStyle(.plain)
                                .help("Show Original")
                            }
                            if let errors = devErrorCount(for: session) {
                                Button {
                                    browserManager.toggleDevPanel(.console)
                                } label: {
                                    Text("\(errors)")
                                        .font(NookDesign.Font.micro.monospacedDigit())
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, NookDesign.Spacing.xs)
                                        .background(Capsule().fill(.red))
                                }
                                .buttonStyle(.plain)
                                .help("Console")
                            }
                        }
                    } else {
                        HStack(spacing: NookDesign.Spacing.xs) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: NookDesign.Size.rowGlyph, weight: .medium))
                                .foregroundStyle(textColor)
                            Text("Search or Enter URL...")
                                .font(NookDesign.Tab.font)
                                .foregroundStyle(textColor)
                        }
                    }
                }
                // The full height of the bar: a click anywhere that is not a button starts editing.
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .pointerStyle(.horizontalText)
                .onTapGesture {
                    guard !isEditing else { return }
                    beginEditing(addressText(for: session) ?? "")
                }
                .modifier(AddressActivationAccessibility(enabled: !isEditing) {
                    beginEditing(addressText(for: session) ?? "")
                })
                // No This Page button (owner, 2026-12-15): Find, Share, Translate and Bookmarks
                // are at the sidebar's foot, the site's settings in Settings, Websites.
            }
            .padding(.horizontal, NookDesign.Spacing.rowPadding)
    }

    /// Taller than the title row's controls (owner, 2026-12-13: "a bit too vertically short").
    private var controlHeight: CGFloat {
        NookDesign.Size.chromeControl + 6
    }

    private var isComposingAddress: Bool {
        (NSApp.keyWindow?.firstResponder as? NSTextInputClient)?.hasMarkedText() ?? false
    }

    /// The visited site what was typed completes to, as Safari does: `aar` shows `onrolston.com`
    /// pale after the caret and Return goes there (owner, 2026-12-13: "I start to type aar… it
    /// should go to my website"). Gone while a row is chosen by hand or after a backspace.
    private var completionHost: String? {
        let typed = addressText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !completionSuppressed, selectedSuggestion == nil, !showsInitialSuggestions,
              typed == addressText.lowercased(),
              let host = searchManager.autofillHost?.lowercased(),
              host.count > typed.count, host.hasPrefix(typed) else { return nil }
        return host
    }

    private var inlineCompletionSuffix: String? {
        completionHost.map { String($0.dropFirst(addressText.count)) }
    }

    private var inlineSuggestions: [SearchManager.SearchSuggestion] {
        let typed = addressText.trimmingCharacters(in: .whitespacesAndNewlines)
        if typed.isEmpty || addressText == prefilledAddress { return initialLocalSuggestions }
        let primary = completionHost.map { SearchManager.SearchSuggestion(text: $0, type: .url) }
            ?? SearchManager.SearchSuggestion(text: typed, type: isLikelyURL(typed) ? .url : .search)
        let found = searchManager.suggestions.filter {
            $0.text.caseInsensitiveCompare(typed) != .orderedSame
        }
        return [primary] + found.prefix(5)
    }

    private var selectedSuggestionIndex: Int {
        guard let selectedSuggestion else { return showsInitialSuggestions ? -1 : 0 }
        return inlineSuggestions.firstIndex(of: selectedSuggestion) ?? (showsInitialSuggestions ? -1 : 0)
    }

    private func moveSuggestionSelection(by direction: Int) {
        let suggestions = inlineSuggestions
        guard !suggestions.isEmpty else { return }
        let index = min(suggestions.count - 1, max(showsInitialSuggestions ? -1 : 0, selectedSuggestionIndex + direction))
        selectedSuggestion = index < 0 || (!showsInitialSuggestions && index == 0) ? nil : suggestions[index]
    }

    /// An AppKit field. It takes focus and selects the
    /// whole address itself the moment it is in the window, so the first key typed replaces the
    /// address, as in Arc and Safari. SwiftUI's TextField gave no dependable way to do that.
    private var inlineAddressField: some View {
        AddressSearchField(text: $addressText,
                                onSubmit: { submitAddress() },
                                onCancel: cancelEditing,
                                onMove: moveSuggestionSelection,
                                onEndEditing: cancelEditing)
            .frame(height: 22)
    }

    private var showsInitialSuggestions: Bool {
        addressText == prefilledAddress || addressText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Local open pages make useful initial rows without disclosing the current URL to a
    /// suggestion provider. The currently displayed page is excluded instead of repeated.
    private var initialLocalSuggestions: [SearchManager.SearchSuggestion] {
        guard let spaceID = windowState.spaceID else { return [] }
        return browserManager.tabs.items(inSpace: spaceID)
            .filter { !$0.isFolder && $0.id != windowState.selectedItemID }
            .prefix(5).compactMap { item in
                let session = browserManager.tabs.session(for: item.id)
                guard let url = session?.url ?? item.url, url != prefilledURL else { return nil }
                let title = item.customTitle ?? session?.title ?? item.displayTitle
                let favicon = session?.favicon ?? FaviconCache.key(for: url).flatMap { FaviconCache.shared.swiftUIImage(for: $0) } ?? Image(systemName: "globe")
                let match = SearchManager.TabMatch(itemID: item.id, title: title, url: url, favicon: favicon)
                return SearchManager.SearchSuggestion(text: title, type: .tab(match))
            }
    }

    /// The field while typing, drawn exactly as at rest: the same fill, height, padding, glyph
    /// and type, so nothing moves on the click (owner, 2026-12-12: "weird layout shift… the
    /// placeholder is like different from the main text"). Suggestions drop below it on one
    /// card of the field's width.
    private var editingAddressPanel: some View {
        let session = browserManager.tabs.selectedSession(in: windowState)
        let hasSuggestions = !inlineSuggestions.isEmpty
        return VStack(spacing: 0) {
            HStack(spacing: NookDesign.Spacing.xs) {
                // The glyph the resting field shows, and only then.
                if session == nil {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: NookDesign.Size.rowGlyph, weight: .medium))
                        .foregroundStyle(textColor)
                } else if isInsecure(for: session) {
                    Image(systemName: "lock.open.fill")
                        .font(.system(size: NookDesign.Size.rowGlyph, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                inlineAddressField
                    // The rest of the completed host, pale, after what was typed.
                    .overlay(alignment: .leading) {
                        if let suffix = inlineCompletionSuffix {
                            (Text(addressText).foregroundColor(.clear) + Text(suffix).foregroundColor(.secondary))
                                .font(NookDesign.Tab.font)
                                .lineLimit(1)
                                .padding(.leading, -Self.fieldTextOffset)
                                .allowsHitTesting(false)
                        }
                    }
                    // The resting placeholder itself, so it is the same text in the same place.
                    .overlay(alignment: .leading) {
                        if addressText.isEmpty {
                            Text("Search or Enter URL...")
                                .font(NookDesign.Tab.font)
                                .foregroundStyle(textColor)
                                .padding(.leading, -Self.fieldTextOffset)
                                .allowsHitTesting(false)
                        }
                    }
                    // Typed text, the placeholder and the resting address start on one pixel.
                    .padding(.leading, Self.fieldTextOffset)
            }
            .padding(.horizontal, NookDesign.Spacing.rowPadding)
            .frame(height: controlHeight)
            .background(NookDesign.Surface.selection(private: windowState.isIncognito), in: NookDesign.Radius.shape(NookDesign.Radius.md))
            if hasSuggestions {
                inlineSuggestionList
            }
        }
        // The sidebar's own ground under the field, so at rest and typing it is one colour.
        .background(NookDesign.Surface.ground(private: windowState.isIncognito), in: NookDesign.Radius.shape(NookDesign.Radius.md))
        .overlay(NookDesign.Radius.shape(NookDesign.Radius.md)
            .strokeBorder(NookDesign.Surface.hairline.opacity(hasSuggestions ? 1 : 0), lineWidth: NookDesign.Size.hairlineWidth))
        .shadow(color: .black.opacity(hasSuggestions ? (colorScheme == .dark ? 0.4 : 0.15) : 0), radius: 16, y: 6)
    }

    /// How far left of its frame the field editor draws text, set back by `editingAddressPanel`.
    /// Measured 2026-12-12: none, typed text starts on the resting address's first pixel.
    private static let fieldTextOffset: CGFloat = 0

    /// Starts typing for a request from ⌘T, ⌘L, New Tab or a new window, once.
    private func takeAddressRequest() {
        guard let palette = windowState.commandPalette, let request = palette.addressRequest else { return }
        palette.addressRequest = nil
        beginEditing(request.prefill)
        opensNewTab = request.opensNewTab
    }

    private var inlineSuggestionList: some View {
        VStack(spacing: 0) {
            ForEach(Array(inlineSuggestions.enumerated()), id: \.offset) { index, suggestion in
                Button {
                    submitAddress(suggestion)
                } label: {
                    HStack(spacing: NookDesign.Spacing.sm) {
                        AddressSuggestionFavicon(suggestion: suggestion)
                            .frame(width: 16, height: 16)
                        // The site only when it fits whole beside the title; a sliver of it
                        // ("…ent.com", a lone dash) read as noise in the narrow sidebar.
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 6) {
                                suggestionTitleText(suggestion)
                                if let host = suggestionHost(suggestion) {
                                    Text("— " + host)
                                        .font(NookDesign.Font.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .fixedSize()
                                }
                            }
                            suggestionTitleText(suggestion)
                        }
                        Spacer(minLength: 0)
                        // As in the palette: an open tab says Switch only on the row the arrows chose.
                        if index == selectedSuggestionIndex, case .tab = suggestion.type {
                            Image(systemName: "arrow.right")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.secondary)
                                .accessibilityLabel("Switch to Tab")
                        }
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, NookDesign.Spacing.sm)
                    .frame(maxWidth: .infinity, minHeight: NookDesign.Size.row, maxHeight: NookDesign.Size.row, alignment: .leading)
                    .background(index == selectedSuggestionIndex ? NookDesign.Surface.fillPressed(private: isPrivate)
                                : index == hoveredSuggestionIndex ? NookDesign.Surface.fill(private: isPrivate) : .clear)
                    .clipShape(NookDesign.Radius.shape(NookDesign.Radius.md))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusable(false)
                .onHoverTracking { hovering in
                    if hovering { hoveredSuggestionIndex = index }
                    else if hoveredSuggestionIndex == index { hoveredSuggestionIndex = nil }
                }
                .accessibilityAddTraits(index == selectedSuggestionIndex ? .isSelected : [])
            }
        }
        .padding(NookDesign.Spacing.xs)
    }

    private func suggestionTitleText(_ suggestion: SearchManager.SearchSuggestion) -> some View {
        Text(suggestionTitle(suggestion))
            .font(NookDesign.Tab.font)
            .lineLimit(1)
            .truncationMode(.tail)
    }

    /// The row's site, with no "www.", or nil when the title already is it.
    private func suggestionHost(_ suggestion: SearchManager.SearchSuggestion) -> String? {
        guard var host = suggestionURL(suggestion)?.host(percentEncoded: false) else { return nil }
        if host.hasPrefix("www.") { host = String(host.dropFirst(4)) }
        let title = suggestionTitle(suggestion).lowercased()
        return title == host || title == "www." + host ? nil : host
    }

    private func suggestionURL(_ suggestion: SearchManager.SearchSuggestion) -> URL? {
        switch suggestion.type {
        case .history(let entry): return entry.url
        case .tab(let match): return match.url
        case .remoteTab(let remote): return remote.url
        case .url: return URL(string: normalizeURL(suggestion.text, queryTemplate: SearchProvider.google.queryTemplate))
        case .search: return nil
        }
    }

    private func suggestionIcon(_ suggestion: SearchManager.SearchSuggestion) -> String {
        switch suggestion.type {
        case .history: return "clock"
        case .search: return "magnifyingglass"
        case .url, .tab: return "globe"
        case .remoteTab: return "laptopcomputer"
        }
    }

    private func suggestionTitle(_ suggestion: SearchManager.SearchSuggestion) -> String {
        if case .history(let entry) = suggestion.type { return entry.displayTitle }
        if case .tab(let match) = suggestion.type { return match.title }
        if case .remoteTab(let remote) = suggestion.type { return remote.title }
        return suggestion.text
    }

    private func beginEditing(_ address: String) {
        searchManager.setTabs(browserManager.tabs, window: windowState)
        searchManager.setHistoryManager(browserManager.historyManager)
        // The address as the bar shows it, with no scheme added (owner, 2026-12-13: "leave it
        // exactly the way the link is").
        let shown = Self.editableAddress(address)
        prefilledURL = address.isEmpty ? nil : URL(string: address)
        prefilledAddress = shown
        addressText = shown
        lastTypedCount = shown.count
        completionSuppressed = false
        selectedSuggestion = nil
        searchManager.clearSuggestions()
        isEditing = true
        windowState.isAddressEditing = true
        windowState.isSidebarResizeHovered = false
        hoverManager.setAddressEditing(true, in: windowState.id)
    }

    private func cancelEditing() {
        guard isEditing else { return }
        windowState.isAddressEditing = false
        hoverManager.setAddressEditing(false, in: windowState.id)
        isEditing = false
        opensNewTab = false
        addressFocused = false
        searchManager.clearSuggestions()
    }

    private func submitAddress(_ chosen: SearchManager.SearchSuggestion? = nil) {
        guard !isComposingAddress else { return }
        let suggestions = inlineSuggestions
        let selected = selectedSuggestion.flatMap { selection in suggestions.first { $0 == selection } }
        let typed = addressText.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = completionHost.map { SearchManager.SearchSuggestion(text: $0, type: .url) }
            ?? (typed.isEmpty ? nil : SearchManager.SearchSuggestion(text: typed, type: isLikelyURL(typed) ? .url : .search))
        // Return on the address as it was goes back to that exact address.
        if chosen == nil, selected == nil, typed == prefilledAddress, let original = prefilledURL {
            let wantsNewTab = opensNewTab
            cancelEditing()
            let canReplace = browserManager.tabs.controllableSession(in: windowState) != nil
            browserManager.tabs.open(url: original, in: windowState,
                                     placement: canReplace && !wantsNewTab ? .replaceCurrent : .newTab)
            return
        }
        guard let suggestion = chosen ?? selected ?? fallback else { return }
        if case .tab(let match) = suggestion.type {
            guard browserManager.tabs.item(match.itemID) != nil else { return }
            cancelEditing()
            browserManager.tabs.select(match.itemID, in: windowState)
            return
        }
        let url: URL?
        switch suggestion.type {
        case .history(let entry): url = entry.url
        case .tab(let match): url = match.url
        case .remoteTab(let remote): url = remote.url
        case .url, .search:
            let template = browserManager.nookSettings?.resolvedSearchEngineTemplate ?? SearchProvider.google.queryTemplate
            url = URL(string: normalizeURL(suggestion.text, queryTemplate: template))
        }
        guard let url else { return }
        let wantsNewTab = opensNewTab
        cancelEditing()
        // Never navigate a live page owned by another window.
        let canReplace = browserManager.tabs.controllableSession(in: windowState) != nil
        browserManager.tabs.open(url: url, in: windowState,
                                 placement: canReplace && !wantsNewTab ? .replaceCurrent : .newTab)
    }

    private var textColor: Color {
        .secondary
    }
    
    private func displayURL(for session: PageSession?) -> String {
        guard let session else { return "" }
        return formatURL(session.url)
    }

    /// What editing the address starts from.
    /// An https address as the resting bar reads: no scheme, no "www.", no slash after a bare
    /// host. Any other scheme (http included, so an insecure page says so) stays whole.
    static func editableAddress(_ address: String) -> String {
        guard address.lowercased().hasPrefix("https://"), let url = URL(string: address), url.host != nil else { return address }
        var text = String(address.dropFirst("https://".count))
        if text.lowercased().hasPrefix("www.") { text.removeFirst(4) }
        if (url.path.isEmpty || url.path == "/"), url.query == nil, url.fragment == nil, text.hasSuffix("/") { text.removeLast() }
        return text
    }

    private func addressText(for session: PageSession?) -> String? {
        session?.url.absoluteString
    }

    private func isInsecure(for session: PageSession?) -> Bool { session?.url.scheme == "http" }
    /// The host, carrying the port when the URL names a non-default one. A development
    /// server at `localhost:3000` is a different origin from one at `localhost:8080`, so
    /// dropping the port left the bar showing the wrong thing. `URL.port` reports a port
    /// that was written out even when it is the scheme's default, so `https://x.com:443`
    /// still reads as `x.com`.
    private func displayHost(for session: PageSession?) -> String {
        session?.url.nookDisplayHost ?? displayURL(for: session)
    }
    private func displayPath(for session: PageSession?) -> String {
        guard let url = session?.url, url.host != nil else { return "" }
        let path = url.path
        // A developer's own server shows its query too: it is usually what is being tested.
        if isDevPage(session), let query = url.query { return path + "?" + query }
        return path == "/" ? "" : path
    }

    private func isDevPage(_ session: PageSession?) -> Bool {
        guard let session, browserManager.nookSettings?.developerModeEnabled == true else { return false }
        return DevHosts.isDevHost(session.url)
    }

    /// Errors since load on a developer's own server, for the badge; nil hides it.
    private func devErrorCount(for session: PageSession?) -> Int? {
        guard isDevPage(session), let count = session?.devCapture?.errorCount, count > 0 else { return nil }
        return count
    }


        private func formatURL(_ url: URL) -> String {
            guard let host = url.host else {
                return url.absoluteString
            }
            
            let cleanHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
            
            return cleanHost
        }
    
    private func copyURLToClipboard(_ urlString: String) {
        NSPasteboard.general.setString(urlString, localOnly: windowState.isIncognito)
        
        // Show checkmark icon briefly, at once (owner, 2026-12-14)
        showCheckmark = true
        
        // Show toast notification
        windowState.isShowingCopyURLToast = true
        
        // Reset checkmark after 1 second
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            showCheckmark = false
        }
        
        // Hide toast after 2 seconds
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            windowState.isShowingCopyURLToast = false
        }
    }
}

/// Expose the collapsed address as an actionable element without combining or overriding
/// the native text field's accessibility tree while editing.
private struct AddressActivationAccessibility: ViewModifier {
    let enabled: Bool
    let action: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { action() }
        } else {
            content
        }
    }
}

private struct AddressSuggestionFavicon: View {
    let suggestion: SearchManager.SearchSuggestion
    @State private var cached: NSImage?

    private var url: URL? {
        switch suggestion.type {
        case .history(let entry): return entry.url
        case .tab(let match): return match.url
        case .remoteTab(let remote): return remote.url
        case .url: return URL(string: normalizeURL(suggestion.text, queryTemplate: SearchProvider.google.queryTemplate))
        case .search: return nil
        }
    }

    var body: some View {
        Group {
            if case .tab(let match) = suggestion.type {
                match.favicon.resizable().scaledToFit()
            } else if let cached {
                Image(nsImage: cached).resizable().scaledToFit()
            } else {
                Image(systemName: url == nil ? "magnifyingglass" : "globe")
                    .font(.system(size: 16)).foregroundStyle(.secondary)
            }
        }
        .task(id: url.flatMap(FaviconCache.key)) {
            cached = nil
            if let host = url.flatMap(FaviconCache.key) { cached = await FaviconCache.shared.cachedImage(for: host) }
        }
    }
}

/// A scoped local monitor dismisses the overlay without swallowing the outside click.
/// Its view covers the panel, so field and suggestion clicks stay inside.
private struct AddressOutsideClickRegion: NSViewRepresentable {
    let onOutsideClick: () -> Void

    final class Region: NSView {
        var onOutsideClick: (() -> Void)?
        private var monitor: Any?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                guard let self, let window = self.window else { return event }
                if event.window !== window || !self.bounds.contains(self.convert(event.locationInWindow, from: nil)) {
                    self.onOutsideClick?()
                }
                return event
            }
        }
        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
        deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
    }
    func makeNSView(context: Context) -> Region {
        let view = Region()
        view.onOutsideClick = onOutsideClick
        return view
    }
    func updateNSView(_ nsView: Region, context: Context) { nsView.onOutsideClick = onOutsideClick }
    static func dismantleNSView(_ nsView: Region, coordinator: ()) { nsView.stop() }
}

/// The address editor's native field, which takes focus itself once it is in the window
/// rather than through FocusState.
private struct AddressSearchField: NSViewRepresentable {
    @Binding var text: String
    let onSubmit: () -> Void
    let onCancel: () -> Void
    let onMove: (Int) -> Void
    let onEndEditing: () -> Void

    final class Field: NSTextField {
        private var didRequestFocus = false

        /// Takes focus with the whole address selected. `selectText` does both; it is repeated
        /// for a few frames because the window may not accept a first responder on the first.
        private func focusAndSelect(attempt: Int) {
            guard let window, attempt < 20 else { return }
            if window.firstResponder !== currentEditor() || currentEditor() == nil {
                selectText(nil)
            }
            if let editor = currentEditor(), window.firstResponder === editor {
                if editor.selectedRange.length != (stringValue as NSString).length { editor.selectAll(nil) }
                alignStart()
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in
                self?.focusAndSelect(attempt: attempt + 1)
            }
        }

        /// AppKit puts a borderless field's editor in a clip view 2.5 pt left of the field and
        /// scrolls it back by that much while the text fits, but a long address, all selected
        /// on click, is left scrolled to zero: it started 2.5 pt left of the resting address
        /// (owner, 2026-12-12: "fix the long address shift too"). Scroll it as a short one is.
        func alignStart() {
            DispatchQueue.main.async { [weak self] in
                guard let clip = self?.currentEditor()?.superview as? NSClipView else { return }
                let x = clip.frame.minX
                guard clip.bounds.minX != x else { return }
                clip.setBoundsOrigin(NSPoint(x: x, y: clip.bounds.minY))
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil, !didRequestFocus else { return }
            didRequestFocus = true
            focusAndSelect(attempt: 0)
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: AddressSearchField
        init(_ parent: AddressSearchField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            DispatchQueue.main.async { [weak self] in self?.parent.onEndEditing() }
        }

        func control(_ control: NSControl, textView: NSTextView,
                     doCommandBy commandSelector: Selector) -> Bool {
            guard !textView.hasMarkedText() else { return false }
            switch commandSelector {
            case #selector(NSResponder.insertNewline(_:)): parent.onSubmit()
            case #selector(NSResponder.cancelOperation(_:)): parent.onCancel()
            case #selector(NSResponder.moveDown(_:)): parent.onMove(1)
            case #selector(NSResponder.moveUp(_:)): parent.onMove(-1)
            default: return false
            }
            return true
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> Field {
        let field = Field()
        // No AppKit placeholder: `editingAddressPanel` shows the resting one in its place.
        // The resting address's face and size (`NookDesign.Tab.font` on the Mac, as the tabs).
        field.font = NSFont(name: "Allo-Medium", size: 15) ?? .systemFont(ofSize: 15)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        // One line, always: a long address scrolls sideways inside the field instead of
        // wrapping, which showed the top of a second row under the first.
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        field.lineBreakMode = .byClipping
        field.maximumNumberOfLines = 1
        field.stringValue = text
        field.delegate = context.coordinator
        field.setAccessibilityLabel("Search or Enter URL...")
        return field
    }

    func updateNSView(_ nsView: Field, context: Context) {
        context.coordinator.parent = self
        if nsView.stringValue != text { nsView.stringValue = text }
    }
}

extension URL {
    /// The host as the address bar shows it, with a non-default port; nil when there is no host.
    var nookDisplayHost: String? {
        guard let host else { return nil }
        let defaultPort = scheme == "https" ? 443 : (scheme == "http" ? 80 : nil)
        guard let port, port != defaultPort else { return host }
        return "\(host):\(port)"
    }
}
