// Licensed under GPL-3.0. See LICENSE.
//
//  BottomBar.swift
//  NookiOS
//
//  The phone's only chrome: a pill at the foot of the screen, low enough that everything
//  is under the thumb. The site's icon and address at the left, the page's menu after
//  them, the tabs at the right. Tapping the address or swiping the bar up pulls it up
//  into a search panel on the keyboard: the field, a dictation button beside it, and
//  results; swiping it down puts it back. Back and forward are the edge swipes.
//  Find on Page swaps the bar for a find bar.
//
//  Reading hides it: scrolling down, or swiping the bar down, takes it off the screen,
//  and scrolling back up returns it. Swiping it sideways changes tab; up opens the tabs.
//

import SwiftUI
import UIKit
import NookDesign
import NookUI
import NookWeb

/// Where the bar is drawn. The phone floats it over the page; the iPad puts it
/// at the foot of the sidebar, where a surface over the sidebar would double
/// its background and the tabs button would duplicate the visible outline.
enum BottomBarStyle {
    case floating
    case sidebar
}

struct BottomBar: View {
    var style: BottomBarStyle = .floating
    /// Driven by the page's scroll direction: true while the reader is moving down the page.
    /// The sidebar's bar never hides.
    @Binding var condensed: Bool
    /// The sheet grows out of the bar when the host passes the namespace it presents with.
    var tabsSource: Namespace.ID?
    /// True while the address is being typed, so the host can set the page back. Setting it
    /// false from outside ends the editing.
    var isEditing: Binding<Bool> = .constant(false)

    @EnvironmentObject private var model: BrowserModel
    @Environment(TabsController.self) private var tabs
    @Environment(BrowserWindowState.self) private var window

    @State private var text = ""
    @State private var search = SearchManager()
    /// Typing after the plus: what is entered opens in a new tab.
    @State private var composingNew = false
    /// Counts the times a row's arrow put its words in the field, so the caret goes to their end.
    @State private var fills = 0
    /// Set while a pull up from the bar has already opened the list.
    @State private var pulledOpen = false
    @State private var dictation = Dictation()
    @FocusState private var isFocused: Bool
    /// The find field has the keyboard.
    @FocusState private var findFocused: Bool

    /// The page in front. Locked private tabs have none as far as the bar is concerned, so
    /// their site's name and icon never show at rest or in a menu.
    private var session: PageSession? {
        model.isPrivate && model.privateLocked ? nil : tabs.selectedSession(in: window)
    }
    /// Off the foot of the screen: while reading down a page, and under the tab view.
    private var isHidden: Bool {
        guard floats else { return false }
        return model.showsSwitcher || (condensed && !isFocused && !isMenu && !model.isFinding)
    }
    private var floats: Bool { style == .floating }
    /// Docked: resting at the foot of the screen, shaped to it.
    private var isDocked: Bool { floats && !isFocused && !isMenu && !isFind }
    /// Find on Page: the same bar, holding the find field instead of the address.
    private var isFind: Bool { floats && model.isFinding && session != nil }
    /// Opened: the bar has grown, in place, into the Menu. Over the tab overview the Menu is
    /// an ordinary sheet instead, since the bar is out of sight there.
    private var isMenu: Bool { floats && model.sheet != nil && !model.showsSwitcher }
    /// How tall the Menu wants to be when it is a page that knows, as Settings does.
    @State private var menuContentHeight: CGFloat?
    @State private var menuExpanded = false

    /// How far a finger on the Menu's grabber has pulled it, up being positive.
    /// The Menu was up as of the last change, so the bar's row knows it is coming back from it.
    @State private var menuWasUp = false
    @State private var menuDrag: CGFloat = 0

    /// Where the Menu rests, and where it is with a finger on it.
    private var menuRest: CGFloat {
        MenuContent.height(content: menuContentHeight ?? HubSheet.expectedHeight(model.sheet), isExpanded: menuExpanded)
    }
    private var menuHeight: CGFloat { MenuContent.pulled(menuRest, by: menuDrag) }
    /// Pulled up: the bar has become the search panel that sits on the keyboard.
    private var isPanel: Bool { floats && isFocused }

    /// The bar changing from one shape to another in one move, with no overshoot.
    static let morph = Animation.spring(response: 0.36, dampingFraction: 1)
    /// Where typed text starts inside the field, so the results below line up with it.
    private static let fieldTextInset: CGFloat = NookDesign.Spacing.xl

    /// Typing, the bar itself rises onto the keyboard, as Safari's does, and the results fill
    /// the screen above it over the darkened page. Nothing else stands in for the bar.
    var body: some View {
        VStack(spacing: NookDesign.Spacing.sm) {
            if isPanel {
                PanelSuggestions(
                    query: text.trimmingCharacters(in: .whitespaces),
                    suggestions: search.suggestions, current: currentMatch,
                    engineID: tabs.settings.searchEngineId, showsRecents: showsRecents,
                    rowInset: NookDesign.Spacing.sm + Self.fieldTextInset,
                    onCurrent: { isFocused = false }, onPick: pick,
                    onSearch: { submit($0) },
                    onFill: { words in
                        text = words + (isLikelyURL(words) ? "" : " ")
                        fills += 1
                    }, onDismiss: { isFocused = false })
                    .frame(maxHeight: .infinity)
            }
            column
        }
        // The results are there the moment typing starts, and gone the moment it ends (owner,
        // 2026-12-14: no waiting to see things, and 2026-12-15: "Those should be instant").
    }

    private var column: some View {
        VStack(spacing: NookDesign.Spacing.md) {
            if isFocused, !floats, !search.suggestions.isEmpty {
                SuggestionList(suggestions: search.suggestions, onPick: pick)
            }
            if model.isFinding, !floats, let session {
                // The iPad's sidebar has no bar to turn into a find bar; it gets one of its own.
                FindBar(session: session, isFocused: $findFocused) { model.isFinding = false }
                    .padding(.horizontal, NookDesign.Spacing.sm)
                    .frame(height: NookDesign.Size.bottomBar)
                    .modifier(BarSurface(floats: true, shape: BottomBar.shape(docked: false)))
                    .transition(.opacity)
            } else {
                bar
            }
        }
        .offset(y: isHidden ? NookDesign.Size.bottomBar * 3 : 0)
        .opacity(isHidden ? 0 : 1)
        .allowsHitTesting(!isHidden)
        // Out of the way fast and smooth, with no overshoot to catch the eye while reading.
        .animation(.spring(response: 0.24, dampingFraction: 1), value: isHidden)
        // Typing comes and goes on the one curve the page's dimming uses, with no overshoot.
        .animation(Self.morph, value: isFocused)
        .animation(NookDesign.Motion.bouncy, value: isMenu)
        // The Menu's resting height springs; a finger on its grabber moves it directly.
        .animation(NookDesign.Motion.bouncy, value: menuRest)
        .onChange(of: isMenu) { _, open in
            menuWasUp = open
            if !open {
                menuExpanded = false
                menuContentHeight = nil
                menuDrag = 0
            }
        }
        // Find opens and closes at once (owner, 2026-12-14); it rises with the keyboard, which
        // moves on its own curve.
        .transaction(value: model.isFinding) { $0.animation = nil; $0.disablesAnimations = true }
        .animation(NookDesign.Motion.bouncy, value: findFocused)
        // Reading on down the page puts the keyboard away; the find bar stays, at the foot.
        .onChange(of: model.radialPick) { _, pick in act(on: pick) }
        .onChange(of: condensed) { _, down in
            if down, isFind { findFocused = false }
        }
        // Results change in place on each keystroke, with no fade: a fade left old and new rows
        // over each other while typing (owner, 2026-12-09).
        .onChange(of: text) { _, typed in
            guard isFocused else { return search.clearSuggestions() }
            // Focusing fills the field with the page's own address; that is not a query yet.
            // Nothing typed yet, the panel shows the recent searches instead.
            if typed.trimmingCharacters(in: .whitespaces).isEmpty || typed == session?.url.absoluteString {
                return search.clearSuggestions()
            }
            // An address stays on the device: only words go to the engine for suggestions.
            search.searchSuggestions(for: typed, includeWebSuggestions: !isLikelyURL(typed))
        }
        .onChange(of: isEditing.wrappedValue) { _, editing in
            if !editing { isFocused = false }
        }
        .onChange(of: isFocused) { _, focused in
            isEditing.wrappedValue = focused
            if focused {
                search.setTabs(tabs, window: window)
                search.setHistoryManager(tabs.history)
                // The panel's list scrolls, so it holds every kind of result.
                search.maxRows = 14
            } else {
                search.clearSuggestions()
                composingNew = false
                dictation.stop()
            }
        }
        // Initial too: a shortcut that launches the app asks before the bar exists.
        .onChange(of: model.wantsCompose, initial: true) { _, wants in
            guard wants else { return }
            model.wantsCompose = false
            // From the list or the Menu: the card closes and the bar rises onto the keyboard
            // in one move, not down to the foot and back up.
            withAnimation(Self.morph) {
                model.sheet = nil
                compose()
            }
        }
        .simultaneousGesture(
            // The swipe covers the whole bar, buttons included. It is judged on letting go, by
            // where the finger was headed, so a quick flick counts as much as a long pull.
            DragGesture(minimumDistance: 8)
                .onChanged { value in
                    // Up from the docked bar the list comes as soon as the pull is plain,
                    // not on letting go.
                    let up = -value.translation.height, across = value.translation.width
                    guard isDocked, !pulledOpen, up > 28, up > abs(across) * 1.5 else { return }
                    pulledOpen = true
                    Haptics.tap()
                    withAnimation(NookDesign.Motion.bouncy) { model.showTabList() }
                }
                .onEnded { value in
                    if pulledOpen { return pulledOpen = false }
                    let reach = value.predictedEndTranslation
                    let across = reach.width, up = -reach.height
                    guard !isMenu, max(abs(across), abs(up)) > 44 else { return }
                    if isFind {
                        // The find bar only knows one swipe: down, and it is done.
                        if up < 0, abs(up) > abs(across) { model.isFinding = false }
                    } else if isFocused {
                        // Pulled down, the bar goes back down the way it came. The results above
                        // it scroll on their own.
                        if up < 0, abs(up) > abs(across) { isFocused = false }
                    } else if abs(across) > abs(up) {
                        // The pages follow the finger: the next one comes in from where it went.
                        model.pageSlide = (across < 0 ? 1 : -1, Date())
                        if across < 0 {
                            tabs.selectNext(in: window)
                        } else {
                            tabs.selectPrevious(in: window)
                        }
                        Haptics.alignment()
                    } else if up > 0, floats {
                        // Up from the bar: the list of tabs, to browse them. No keyboard; a
                        // tap on the address is the way to type.
                        Haptics.tap()
                        model.showTabList()
                    } else if floats {
                        condensed = true
                    }
                }
        )
    }

    /// A tap on the docked address: typing, or, with private tabs locked, the list and its
    /// Unlock button first.
    private func openAddress() {
        if model.isPrivate && model.privateLocked { model.showTabList() } else { isFocused = true }
    }

    /// The docked address as VoiceOver reads it: the host, never a locked private page's.
    private var addressValue: String {
        if model.isPrivate && model.privateLocked { return "Private tabs locked" }
        guard let host = session?.url.host() else { return "" }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// The sideways swipe's change of tab, for VoiceOver's actions.
    private func stepTab(forward: Bool) {
        guard !(model.isPrivate && model.privateLocked) else { return model.showTabList() }
        model.pageSlide = (forward ? 1 : -1, Date())
        if forward { tabs.selectNext(in: window) } else { tabs.selectPrevious(in: window) }
    }

    private var bar: some View {
        ZStack(alignment: .top) {
        if isMenu {
            // The grabber is part of the Menu and rides up with it; the Menu fades in a little
            // sooner than other changes of shape, so the grabber is there early.
            menu
                // VoiceOver stays in the Menu while it is up, not on the page behind it.
                .accessibilityAddTraits(.isModal)
                .transition(Self.menuSwap)
        } else if isFind, let session {
            FindBar(session: session, isFocused: $findFocused) { model.isFinding = false }
                .padding(.horizontal, NookDesign.Spacing.lg)
                .frame(height: Self.dockedHeight)
                .transition(Self.swap)
        } else {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                AddressField(
                    session: session, text: $text, isFocused: $isFocused, startsEmpty: composingNew,
                    completion: completion, caretToEnd: fills,
                    prompt: dictation.isListening ? "Listening…" : composingNew ? "Search in a new tab" : "Search or address",
                    showsFavicon: floats, idleInset: floats ? NookDesign.Size.row - NookDesign.Spacing.sm : 0
                ) {
                    submit(text, completes: true)
                }
                // Docked, the address is a label: a tap anywhere on it opens the panel, and
                // the field itself never competes with the bar's swipes.
                .allowsHitTesting(!isDocked)
                // VoiceOver reads the docked address once, as the button laid over it.
                .accessibilityHidden(isDocked)
                .overlay {
                    if isDocked {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { openAddress() }
                            // The bar's swipes, for VoiceOver and Full Keyboard Access, which
                            // cannot make them: the list of tabs and the tab either side.
                            .accessibilityElement()
                            .accessibilityLabel("Address")
                            .accessibilityValue(addressValue)
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction { openAddress() }
                            .accessibilityAction(named: "Show Tabs") { model.showTabList() }
                            .accessibilityAction(named: "Next Tab") { stepTab(forward: true) }
                            .accessibilityAction(named: "Previous Tab") { stepTab(forward: false) }
                            // Held: the page's whole address, and what can be done with an address.
                            .contextMenu {
                                if UIPasteboard.general.hasStrings {
                                    Button("Paste and Go", systemImage: "doc.on.clipboard") {
                                        if let pasted = UIPasteboard.general.string { model.navigate(pasted) }
                                    }
                                }
                                if let session {
                                    Button("Copy Link", systemImage: "link") {
                                        UIPasteboard.general.setURL(session.addressForSharing, localOnly: session.isPrivate)
                                        model.flash("Link copied.")
                                    }
                                }
                            } preview: {
                                // The address Copy Link gives, tracking tags already gone.
                                Text(session?.addressForSharing.absoluteString ?? "")
                                    .font(NookDesign.Font.bodyRegular)
                                    .lineLimit(3)
                                    .padding(NookDesign.Spacing.xl)
                                    .frame(width: 320, alignment: .leading)
                            }
                    }
                }
                .padding(.leading, isFocused ? Self.fieldTextInset : 0)
                .overlay(alignment: .trailing) {
                    if isDocked {
                        // What can be done to this page, at the end of its address.
                        BarButton(symbol: "ellipsis", label: "This Page", isEnabled: session != nil, isSmall: true) {
                            model.opensPageTools = true
                            model.present(.tabs)
                        }
                        .transition(Self.pop)
                    }
                }
                .background {
                    // The address is a capsule of its own in the bar, as it is in the panel.
                    if isPanel || isDocked { Capsule().fill(NookDesign.Surface.fillPressed(private: window.isIncognito)).padding(.vertical, 3) }
                }

                if isPanel {
                    // Dictation, where the plus stands at rest and drawn the same way, lit
                    // while it listens: typing, the bar is the same bar.
                    BarButton(
                        symbol: "mic.fill", label: dictation.isListening ? "Stop Dictation" : "Dictate",
                        isSmall: true, tint: dictation.isListening ? NookDesign.Surface.accent : nil
                    ) {
                        dictation.toggle(onText: { text = $0 }, onProblem: { model.flash($0) })
                    }
                    .transition(Self.pop)
                }

                if isFocused, !floats {
                    BarButton(symbol: "xmark", label: "Cancel") { isFocused = false }
                } else if isDocked {
                    // A new tab, at the right; held, a new private tab. Back is the edge swipe.
                    NewTabButton(
                        onNewTab: { compose() },
                        onPrivateTab: { newPrivateTab() }
                    )
                    .transition(Self.pop)
                }
            }
            .frame(height: NookDesign.Size.bottomBar)
            .padding(.top, isPanel || isDocked ? (Self.dockedHeight - NookDesign.Size.bottomBar) / 2 : 0)
        }
        .padding(.horizontal, isPanel || isDocked ? NookDesign.Spacing.sm : NookDesign.Spacing.md)
        // Hung from the top in both shapes, so the row rides the bar's top edge as it rises.
        .frame(maxHeight: .infinity, alignment: floats ? .top : .center)
        // Back from the Menu, the address waits for the card to come down to the bar's size;
        // shown at once it sat at the top of the tall card and rode down with it, over the
        // list's fade (owner, 2026-12-15: the close was "a little rough").
        .transition(menuWasUp ? Self.afterMenu : Self.swap)
        }
        }
        .frame(
            height: isMenu ? menuHeight : isPanel ? Self.dockedHeight : isFind ? Self.dockedHeight
                : isDocked ? Self.dockedHeight : nil,
            alignment: floats ? .top : .center)
        // One moving thing: what is inside rides with the bar as it grows into the panel or
        // the Menu, instead of each piece finding its own way to where it ends up.
        .geometryGroup()
        .modifier(ChromeClip(shape: floats ? chromeShape : nil))
        .background { surface }
        .modifier(TabsSource(namespace: floats ? tabsSource : nil))
        .padding(.horizontal, floats ? 0 : NookDesign.Spacing.rowPadding)
        .padding(.vertical, floats ? 0 : NookDesign.Spacing.md)
    }

    private var menu: some View {
        MenuContent(contentHeight: $menuContentHeight, isExpanded: $menuExpanded, drag: $menuDrag)
    }

    /// Flat and solid, and one piece: the same fill in every state, its corners and its reach
    /// changing under it, so the bar turns into the panel or the Menu instead of one surface
    /// fading out as another fades in. In private browsing all of it is the private navy.
    @ViewBuilder
    private var surface: some View {
        if floats {
            // The list of tabs is the bar's own colour, as the search panel is.
            ChromeFill(shape: chromeShape, color: isMenu && model.sheet != .list ? Self.menuColor(private: window.isIncognito) : barColor)
                // A rim of its own, so a pale bar still has an edge over a white page.
                .overlay { chromeShape.strokeBorder(Color.primary.opacity(0.14), lineWidth: NookDesign.Size.hairlineWidth) }
                .shadow(color: .black.opacity(0.28), radius: 18, y: 6)
        } else {
            NookDesign.Radius.shape(NookDesign.Radius.xl).fill(NookDesign.Surface.fill)
        }
    }

    /// Docked it is a pill: every corner half its height. Opened into the Menu, all four
    /// corners are the screen's own curve drawn a gap further in.
    /// Typing, it stays the same pill, risen onto the keyboard. Over the keyboard, as the
    /// find bar is while typing, it is a plain rounded bar.
    private var chromeShape: UnevenRoundedRectangle {
        let top: CGFloat, bottom: CGFloat
        if isMenu {
            (top, bottom) = (Self.menuRadius, Self.menuRadius)
        } else if isFind, findFocused {
            (top, bottom) = (Self.liftedRadius, Self.liftedRadius)
        } else {
            (top, bottom) = (Self.pillRadius, Self.pillRadius)
        }
        return UnevenRoundedRectangle(
            topLeadingRadius: top, bottomLeadingRadius: bottom,
            bottomTrailingRadius: bottom, topTrailingRadius: top, style: .continuous)
    }

    /// What is inside the bar changes places without the two showing through each other:
    /// the old goes at once, and the new arrives as the bar reaches its new size, as before
    /// build 54 (owner, 2026-12-15: the Menu's motion back; its contents popping in and out
    /// while the bar still moved made the close rough).
    private static let swap = AnyTransition.asymmetric(
        insertion: .opacity.animation(.easeOut(duration: 0.12).delay(0.04)),
        removal: .opacity.animation(.easeOut(duration: 0.06)))
    private static let afterMenu = AnyTransition.asymmetric(
        insertion: .opacity.animation(.easeOut(duration: 0.1).delay(0.17)),
        removal: .opacity.animation(.easeOut(duration: 0.06)))
    private static let menuSwap = AnyTransition.asymmetric(
        insertion: .opacity.animation(.easeOut(duration: 0.1)),
        removal: .opacity.animation(.easeOut(duration: 0.06)))
    /// The bar's own buttons come and go at once as typing starts and ends (owner, 2026-12-14);
    /// they shrank away and popped back.
    private static let pop = AnyTransition.identity

    private var barColor: Color { window.isIncognito ? NookDesign.Surface.privateBar : NookDesign.Surface.bar }

    /// The Menu is the sheet's flat colour, so its cards and tiles stand off it; private, it
    /// is the private bar's navy, the same as the bar it grows from.
    static func menuColor(private isPrivate: Bool) -> Color { isPrivate ? NookDesign.Surface.privateBar : NookDesign.Surface.sheet }

    static func shape(docked: Bool) -> ConcentricRectangle {
        ConcentricRectangle(corners: .fixed(NookDesign.Radius.xl))
    }

    /// One gap for the docked bar and for the Menu it grows into, so nothing shifts sideways
    /// between the two.
    static let edgeGap: CGFloat = 8
    static let menuGap: CGFloat = edgeGap
    /// The screen's corner, drawn `edgeGap` further in.
    static let menuRadius: CGFloat = max(dockedHeight / 2, screenCornerRadius - edgeGap)
    static let dockedHeight: CGFloat = 60
    static let pillRadius: CGFloat = dockedHeight / 2
    /// The pill stands in from the sides and higher off the foot: a shape of its own, not
    /// an echo of the screen's corners.
    static let sideGap: CGFloat = 18
    static let footGap: CGFloat = 22
    /// The bar's corners while it floats over the keyboard.
    static let liftedRadius: CGFloat = 26

    /// The radius of the screen's own corners. UIKit knows it but does not publish it; a
    /// phone that will not say gets the radius of the current Pro screens.
    static let screenCornerRadius: CGFloat = {
        let key = ["Radius", "Corner", "display", "_"].reversed().joined()
        let radius = (UIScreen.main.value(forKey: key) as? CGFloat) ?? 0
        return radius > 20 ? radius : 55
    }()

    /// The page in front, offered first when what is typed is its own name or address. The
    /// shared search leaves the selected tab out, which on a phone hides the obvious answer.
    private var currentMatch: PanelSuggestions.Current? {
        guard isPanel, let session, session.url != TabsController.homeURL else { return nil }
        let typed = text.trimmingCharacters(in: .whitespaces).lowercased()
        guard typed.count > 1, typed != session.url.absoluteString.lowercased() else { return nil }
        let title = session.title
        guard session.url.absoluteString.lowercased().contains(typed) || title.lowercased().contains(typed) else { return nil }
        return .init(title: title.isEmpty ? (session.url.host() ?? "") : title, url: session.url, favicon: session.favicon)
    }

    /// What is asked of the address field from elsewhere: a new tab, or a search.
    private func act(on pick: RadialItem?) {
        guard let pick else { return }
        model.radialPick = nil
        switch pick {
        case .newTab: compose()
        // The same door as a tap on the address: locked private tabs get the list first.
        case .search: openAddress()
        }
    }

    /// The plus: the panel comes up empty, and what is typed opens in a new tab. The tap's
    /// one tick comes from `HapticTaps`, so none is played here.
    private func compose() {
        // Locked private tabs: the list and its Unlock button first.
        if model.isPrivate && model.privateLocked { return model.showTabList() }
        composingNew = true
        isFocused = true
        // Said at once, so the page behind dims in the same move.
        isEditing.wrappedValue = true
    }

    /// Into the private tabs, then the panel for a new one. Locked private tabs ask for
    /// Face ID first, and the panel waits for that.
    private func newPrivateTab() {
        withTransaction(BrowserModel.instant) { model.showPrivate() }
        // Locked, the private list comes up with its Unlock button instead.
        guard !model.privateLocked else {
            withAnimation(NookDesign.Motion.bouncy) { model.showTabList() }
            return
        }
        compose()
    }

    /// The rest of the site history knows best for what is typed, shown pale after the
    /// typing and taken by Go, as Safari does: "fac" goes to facebook.com.
    private var completion: String? {
        guard isFocused, let host = search.autofillHost, !text.isEmpty, text.count < 40,
              text.count < host.count, !text.contains(" "), host.hasPrefix(text.lowercased()) else { return nil }
        return String(host.dropFirst(text.count))
    }

    /// Nothing typed yet, or only the page's own address: the panel offers the recent
    /// searches, as Safari does. Private tabs keep none.
    private var showsRecents: Bool {
        !window.isIncognito
            && (text.trimmingCharacters(in: .whitespaces).isEmpty || text == session?.url.absoluteString)
    }

    /// Go, a row or a recent search. Only Go takes the pale completion; a row is what it says.
    private func submit(_ typed: String, completes: Bool = false) {
        let input = (completes ? completion.map { typed + $0 } : nil) ?? typed
        guard !input.trimmingCharacters(in: .whitespaces).isEmpty else { return isFocused = false }
        // Searches are remembered for the empty panel; addresses and private tabs are not.
        if !window.isIncognito, !isLikelyURL(input) { RecentSearches.shared.add(input) }
        if composingNew { model.openInNewTab(input) } else { model.navigate(input) }
        isFocused = false
    }

    private func pick(_ suggestion: SearchManager.SearchSuggestion) {
        switch suggestion.type {
        case .tab(let match):
            tabs.select(match.itemID, in: window)
            isFocused = false
        case .history(let entry):
            submit(entry.url.absoluteString)
        case .remoteTab(let match):
            submit(match.url.absoluteString)
        case .search, .url:
            submit(suggestion.text)
        }
    }
}

/// The plus at the bar's right, as quiet as the ellipsis: a tap opens the panel for a new
/// tab, and a hold opens a new private tab. The list of tabs is the bar's swipe up and the
/// page's double tap.
private struct NewTabButton: View {
    let onNewTab: () -> Void
    let onPrivateTab: () -> Void

    var body: some View {
        Glyph("plus", size: NookDesign.Size.favicon - 5)
            .foregroundStyle(.secondary)
            .frame(width: NookDesign.Size.row, height: NookDesign.Size.bottomBar)
            .contentShape(Rectangle())
            .onTapGesture { onNewTab() }
            .onLongPressGesture(minimumDuration: 0.4) {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                onPrivateTab()
            }
            .accessibilityElement()
            .accessibilityLabel("New Tab")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onNewTab() }
            .accessibilityAction(named: "New Private Tab") { onPrivateTab() }
    }
}

/// A glyph button inside the bar.
struct BarButton: View {
    let symbol: String
    let label: String
    var isEnabled = true
    /// A quieter, smaller glyph for the button that is not the main one.
    var isSmall = false
    /// A color for the glyph when the button stands for something that is on.
    var tint: Color? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Glyph(symbol, size: NookDesign.Size.favicon - (isSmall ? 6 : 3))
                .foregroundStyle(
                    !isEnabled ? AnyShapeStyle(.quaternary) : tint.map { AnyShapeStyle($0) }
                        ?? (isSmall ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary)))
                .frame(width: NookDesign.Size.row, height: NookDesign.Size.bottomBar)
                .contentShape(Rectangle())
        }
        .buttonStyle(BouncyPress(scale: 0.8))
        .disabled(!isEnabled)
        .accessibilityLabel(label)
    }
}

/// Lets the tab sheet grow out of the bar when the host passes the namespace it presents with.
private struct TabsSource: ViewModifier {
    let namespace: Namespace.ID?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let namespace {
            content.matchedTransitionSource(id: "hub", in: namespace)
        } else {
            content
        }
    }
}

/// The surface of the find bar and the iPad's suggestion card: a tinted fill over a page, with a
/// heavy orange edge in private browsing; a quiet fill in the sidebar, which has its own
/// background.
struct BarSurface<S: Shape>: ViewModifier {
    let floats: Bool
    let shape: S

    @Environment(BrowserWindowState.self) private var window

    @ViewBuilder
    func body(content: Content) -> some View {
        if floats {
            content
                .background { shape.fill(window.isIncognito ? NookDesign.Surface.privateBar : NookDesign.Surface.bar) }
                .overlay { shape.stroke(NookDesign.Surface.hairline, lineWidth: NookDesign.Size.hairlineWidth) }
        } else {
            content.background(NookDesign.Surface.fill, in: shape)
        }
    }
}

/// What the address field offers while typing: open tabs, history, other devices' tabs
/// and searches, best first, in a card above the bar.
private struct SuggestionList: View {
    let suggestions: [SearchManager.SearchSuggestion]
    /// False inside the search panel, which is already a surface.
    var isCarded = true
    /// Where each row's icon starts. The panel passes its field's text inset, so the icons
    /// stand in one column with what is typed.
    var rowInset: CGFloat = NookDesign.Spacing.rowPadding
    /// The page in front, when what is typed matches it.
    var current: Current? = nil
    var onCurrent: () -> Void = {}
    let onPick: (SearchManager.SearchSuggestion) -> Void

    struct Current {
        let title: String
        let url: URL
        let favicon: Image?
    }

    /// The card sits on the keyboard, so it shows what fits without scrolling.
    private static let limit = 5

    var body: some View {
        VStack(spacing: 0) {
            if let current {
                row(title: current.title, detail: current.url.host(), note: "This Tab", action: onCurrent) {
                    if let favicon = current.favicon {
                        favicon.resizable().scaledToFit()
                            .frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
                            .clipShape(NookDesign.Radius.shape(NookDesign.Radius.xs))
                    } else {
                        Glyph("globe", size: NookDesign.Size.rowGlyph).foregroundStyle(.secondary)
                    }
                }
            }
            ForEach(others.prefix(Self.limit - (current == nil ? 0 : 1))) { suggestion in
                row(title: suggestion.text, detail: detail(for: suggestion), note: nil, action: { onPick(suggestion) }) {
                    icon(for: suggestion)
                }
            }
        }
        .padding(.vertical, isCarded ? NookDesign.Spacing.sm : 0)
        .background {
            if isCarded {
                Color.clear.modifier(BarSurface(floats: true, shape: NookDesign.Radius.shape(NookDesign.Radius.xxl)))
            }
        }
    }

    /// Everything but a second copy of the page in front, which history would offer again.
    private var others: [SearchManager.SearchSuggestion] {
        guard let current else { return suggestions }
        return suggestions.filter {
            if case .history(let entry) = $0.type { return entry.url != current.url }
            return true
        }
    }

    private func row<Icon: View>(
        title: String, detail: String?, note: String?, action: @escaping () -> Void, @ViewBuilder icon: () -> Icon
    ) -> some View {
        Button(action: action) {
            HStack(spacing: NookDesign.Spacing.md) {
                icon()
                    .frame(width: NookDesign.Size.favicon + NookDesign.Spacing.sm, alignment: .leading)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title)
                        .font(NookDesign.Font.body)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if let detail {
                        Text(detail)
                            .font(NookDesign.Font.secondary)
                            .foregroundStyle(.tertiary)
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
            .frame(height: NookDesign.Tab.height + NookDesign.Spacing.xs)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// The site's own icon for an open tab or a visited page; a glyph for the rest.
    @ViewBuilder
    private func icon(for suggestion: SearchManager.SearchSuggestion) -> some View {
        switch suggestion.type {
        case .tab(let match):
            match.favicon.resizable().scaledToFit()
                .frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
                .clipShape(NookDesign.Radius.shape(NookDesign.Radius.xs))
        case .history(let entry):
            SiteIcon(url: entry.url, fallback: "clock")
        case .remoteTab(let match):
            SiteIcon(url: match.url, fallback: "laptopcomputer.and.iphone")
        case .search, .url:
            Glyph(symbol(for: suggestion), size: NookDesign.Size.rowGlyph).foregroundStyle(.secondary)
        }
    }

    private func symbol(for suggestion: SearchManager.SearchSuggestion) -> String {
        switch suggestion.type {
        case .search: "magnifyingglass"
        case .url: "globe"
        case .tab: "square.on.square"
        case .history: "clock"
        case .remoteTab: "laptopcomputer.and.iphone"
        }
    }

    private func detail(for suggestion: SearchManager.SearchSuggestion) -> String? {
        switch suggestion.type {
        case .search, .url: nil
        case .tab(let match): match.url.host()
        case .history(let entry): entry.url.host()
        case .remoteTab(let match): match.deviceName
        }
    }
}

/// Clips the floating bar to its shape; the sidebar's bar is left alone.
private struct ChromeClip: ViewModifier {
    let shape: UnevenRoundedRectangle?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let shape {
            content.clipShape(shape)
        } else {
            content
        }
    }
}

/// The Menu's pages with a strip at the head to pull it taller or away. The bar grows into
/// this on a page, and the tab view raises the very same thing, so the two cannot differ.
struct MenuContent: View {
    @Binding var contentHeight: CGFloat?
    @Binding var isExpanded: Bool
    /// How far the grabber has been pulled, up being positive, while a finger is on it.
    @Binding var drag: CGFloat

    @EnvironmentObject private var model: BrowserModel

    private static var most: CGFloat { UIScreen.main.bounds.height * 0.86 }

    /// How tall the Menu stands: what its page asks for, or a little over half the screen,
    /// and nearly all of it when pulled up.
    static func height(content: CGFloat?, isExpanded: Bool) -> CGFloat {
        isExpanded ? most : min(content ?? UIScreen.main.bounds.height * HubSheet.listShare, most)
    }

    /// The height with a finger on the grabber: it follows the finger, stiffly past the top,
    /// and never below the bar it came from.
    static func pulled(_ rest: CGFloat, by drag: CGFloat) -> CGFloat {
        let height = rest + drag
        if height > most { return most + (height - most) * 0.15 }
        return max(height, BottomBar.dockedHeight)
    }

    var body: some View {
        HubSheet(onHeight: { contentHeight = $0 })
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Its own clip as well as the bar's: Settings' scroll view drew past the card's
            // corners, over the page, with only the bar's (seen 2026-12-13).
            .clipShape(RoundedRectangle(cornerRadius: BottomBar.menuRadius, style: .continuous))
            .overlay(alignment: .top) {
                MenuGrabber(isExpanded: $isExpanded, drag: $drag)
            }
    }
}

/// The strip at the head of the Menu: pulled up it stands the Menu taller, pulled down it
/// sets it back or closes it.
struct MenuGrabber: View {
    @Binding var isExpanded: Bool
    @Binding var drag: CGFloat

    @EnvironmentObject private var model: BrowserModel

    var body: some View {
        Capsule()
            .fill(.tertiary)
            .frame(width: NookDesign.Size.row - NookDesign.Spacing.md, height: NookDesign.Spacing.xs)
            .padding(.top, NookDesign.Spacing.md)
            .frame(maxWidth: .infinity, minHeight: 34, alignment: .top)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .global)
                    .onChanged { drag = -$0.translation.height }
                    .onEnded { value in
                        let up = -value.predictedEndTranslation.height
                        withAnimation(NookDesign.Motion.bouncy) {
                            drag = 0
                            if up > 40 {
                                isExpanded = true
                            } else if up < -40 {
                                if isExpanded { isExpanded = false } else { model.sheet = nil }
                            }
                        }
                    }
            )
            .accessibilityHidden(true)
    }
}

/// The Menu over the tab view, where there is no bar to grow from: the same card, at the
/// same place and size, rising from the foot of the screen. It is always in the tab view's
/// stack, so the card can slide up and back down instead of only fading.
struct FloatingMenu: View {
    @EnvironmentObject private var model: BrowserModel
    @Environment(BrowserWindowState.self) private var window

    @State private var contentHeight: CGFloat?
    @State private var isExpanded = false
    @State private var drag: CGFloat = 0

    private var rest: CGFloat {
        MenuContent.height(content: contentHeight ?? HubSheet.expectedHeight(model.sheet), isExpanded: isExpanded)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: BottomBar.menuRadius, style: .continuous)
        ZStack(alignment: .bottom) {
            if model.sheet != nil {
                Color.black.opacity(0.4)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { model.sheet = nil }
                    .transition(.opacity)
                MenuContent(contentHeight: $contentHeight, isExpanded: $isExpanded, drag: $drag)
                    .frame(height: MenuContent.pulled(rest, by: drag), alignment: .top)
                    .geometryGroup()
                    .clipShape(shape)
                    .background {
                        ChromeFill(shape: shape, color: BottomBar.menuColor(private: window.isIncognito))
                            .shadow(color: .black.opacity(0.28), radius: 18, y: 6)
                    }
                    .padding(.horizontal, BottomBar.menuGap)
                    .padding(.bottom, BottomBar.menuGap)
                    .ignoresSafeArea(.container, edges: .bottom)
                    .transition(.move(edge: .bottom))
                    .zIndex(1)
            }
        }
        // Opens and closes at once (owner, 2026-12-14); a drag on the grabber settles on its spring.
        .transaction(value: model.sheet == nil) { $0.animation = nil; $0.disablesAnimations = true }
        .onChange(of: model.sheet == nil) { _, closed in
            if closed {
                isExpanded = false
                contentHeight = nil
                drag = 0
            }
        }
    }
}
