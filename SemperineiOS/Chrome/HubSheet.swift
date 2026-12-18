// Licensed under GPL-3.0. See LICENSE.
//
//  HubSheet.swift
//  NookiOS
//
//  The phone's Menu. The tab list holds the favorites, the pinned tabs and the tabs;
//  This Page holds the tools for the page in front, and nothing else. The gear
//  pushes Settings in from the right and a chevron pushes it back; nothing closes and
//  reopens. On a phone the bar grows into it; the iPad shows it as a sheet.
//
//  Private browsing shows only its own tabs here, over the way to end it.
//

import SwiftUI
import NookDesign
import NookTabsCore
import NookUI
import NookWeb

struct HubSheet: View {
    @EnvironmentObject private var model: BrowserModel

    /// Set when the Menu lives inside the bar rather than in a sheet: told how tall the page
    /// in front wants to be, or nil when it has no height of its own.
    var onHeight: ((CGFloat?) -> Void)? = nil

    @State private var detent: PresentationDetent = .medium
    /// The page last asked for, kept so the sheet does not turn while it slides away.
    @State private var lastPage: ChromeSheet?
    @State private var settingsReturn: ChromeSheet = .tabs
    /// Settings is only as tall as what is in it, so it stays at the foot of the screen.
    @State private var settingsHeight = HubSheet.lastSettingsHeight
    @State private var menuHeight = HubSheet.lastMenuHeight

    /// How tall each page stood last time, so the Menu opens straight to the right height
    /// instead of guessing and then correcting itself.
    private static var lastSettingsHeight: CGFloat = 560
    private static var lastMenuHeight: CGFloat = 420
    /// This Page stands as tall as all of its tools, so none is below a scroll; past this
    /// it would meet the status bar.
    private static var menuCap: CGFloat { UIScreen.main.bounds.height * 0.86 }

    /// The list of tabs stands this share of the screen when it opens.
    static let listShare: CGFloat = 0.52   // 0.6 until 2026-12-15 (owner: "a tad shorter")

    static func expectedHeight(_ page: ChromeSheet?) -> CGFloat {
        page == .list ? UIScreen.main.bounds.height * listShare
            : page == .history ? menuCap
            : page == .settings ? lastSettingsHeight : min(lastMenuHeight, menuCap)
    }

    /// What the page in front asks for: the list of tabs has no height of its own, and
    /// History stands as tall as the Menu may.
    private var wanted: CGFloat? {
        page == .list ? nil : page == .history ? Self.menuCap
            : page == .settings ? settingsHeight : min(menuHeight, Self.menuCap)
    }

    private var detents: Set<PresentationDetent> {
        page == .settings ? [.height(settingsHeight), .large] : [.medium, .large]
    }

    private var page: ChromeSheet { model.sheet ?? lastPage ?? .tabs }

    var body: some View {
        // Both pages hang from the top, so while the card changes height neither drifts up or
        // down. Settings pushes in from the right as the tabs leave to the left, and going
        // back is the same push the other way.
        ZStack(alignment: .top) {
            if page == .settings {
                SettingsPage(onBack: { turn(to: settingsReturn) }, contentHeight: $settingsHeight)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                    .zIndex(1)
            } else if page == .history {
                HistoryPage(onBack: { turn(to: .tabs) })
                    .frame(maxHeight: .infinity, alignment: .top)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                    .zIndex(1)
            } else if page == .list {
                TabListPage()
                    .frame(maxHeight: .infinity, alignment: .top)
                    .transition(.opacity)
            } else {
                TabsPage(contentHeight: $menuHeight) { turn(to: .settings) }
                    .frame(maxHeight: .infinity, alignment: .top)
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        .presentationDetents(detents, selection: $detent)
        .presentationDragIndicator(.visible)
        .presentationBackground(NookDesign.Surface.sheet)
        .onChange(of: wanted, initial: true) { _, _ in
            // Read here, not taken from the change: the first call is handed the value from
            // before the pages were measured.
            Self.lastSettingsHeight = settingsHeight
            Self.lastMenuHeight = menuHeight
            onHeight?(wanted)
        }
        .onAppear {
            lastPage = model.sheet
            if page == .settings { detent = .height(settingsHeight) }
        }
        .onChange(of: model.sheet) { old, sheet in
            guard let sheet else { return }
            // Settings goes back to the page it was opened from: This Page or the tab list.
            if sheet == .settings, let old, old != .settings { settingsReturn = old }
            lastPage = sheet
            detent = sheet == .settings ? .height(settingsHeight) : .medium
        }
        .onChange(of: settingsHeight) { _, height in
            // More unfolding makes the page taller; the sheet follows it.
            if page == .settings, detent != .large { detent = .height(height) }
        }
    }

    private func turn(to page: ChromeSheet) {
        model.present(page)
    }
}

// MARK: - The tabs as a list

/// The open tabs as rows, in the same card the Menu is. A row goes to its tab and the card
/// goes away; pulling it down or tapping the page behind it closes it, so it has no close
/// button of its own. The ghost in the header slides the list over to the private tabs and
/// back. Locked, the private rows are blurred under a small Unlock button.
private struct TabListPage: View {
    @EnvironmentObject private var model: BrowserModel
    @Environment(TabsController.self) private var tabs

    private var isPrivate: Bool { model.isPrivate }
    /// The space's bookmarks in place of its tabs (`BookmarksPage`); never in private. Back in
    /// the header (owner, 2026-12-17: "put bookmarks back in the button so there's less vertical
    /// clutter"), after a day as a dropdown atop the list.
    @State private var showsBookmarks = false
    /// A tab dragged from the list is over the bookmark circle.
    @State private var bookmarkTargeted = false
    private var privateIsEmpty: Bool {
        model.privateWindow.map { tabs.openOrder(in: $0).isEmpty } ?? true
    }
    private var locked: Bool { isPrivate && model.privateLocked && !privateIsEmpty }

    var body: some View {
        ZStack(alignment: .top) {
            // Each side keeps its own window, so the one sliding away still shows its own rows.
            if isPrivate, let privateWindow = model.privateWindow {
                Group {
                    if privateIsEmpty {
                        privateWelcome
                    } else {
                        TabListRows(window: privateWindow, onSelect: close)
                            .blur(radius: locked ? 16 : 0)
                            // Locked rows are not read aloud either; Unlock above them is.
                            .accessibilityHidden(locked)
                            .allowsHitTesting(!locked)
                            .overlay {
                                if locked { lockPanel }
                            }
                    }
                }
                .environment(privateWindow)
                .transition(.move(edge: .trailing).combined(with: .opacity))
            } else if showsBookmarks {
                BookmarksPage(window: model.regularWindow, onOpen: close)
                    .environment(model.regularWindow)
            } else {
                TabListRows(window: model.regularWindow, onSelect: close, onBookmarks: {
                    var instant = Transaction(); instant.disablesAnimations = true
                    withTransaction(instant) { showsBookmarks = true }
                })
                    .environment(model.regularWindow)
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .clipped()
        .safeAreaBar(edge: .top) { header }
        // VoiceOver's scrub and a keyboard's Escape close the list, which has no close button.
        .accessibilityAction(.escape) { close() }
        .onKeyPress(.escape) {
            close()
            return .handled
        }
    }

    private func close() {
        model.sheet = nil
        // Picked over the gallery, the tab opens straight away.
        model.hideSwitcher()
    }

    /// The page behind the list, for the header's Back, Forward and Reload.
    private var session: PageSession? { model.selectedSession }

    private var header: some View {
        // No title (owner, 2026-12-17: "remove the tabs label… just put back forward and
        // refresh there… new tab on the far right… bookmarks to the left of it"): the page's
        // Back, Forward and Reload at the left, then the private ghost, the bookmarks and New Tab
        // at the right. Settings is in This Page's header and ⌘,; six circles are all a phone fits.
        HStack(spacing: NookDesign.Spacing.md) {
            let back = session?.canGoBackOrReturn ?? false
            let forward = session?.canGoForward ?? false
            SheetCircle(symbol: "chevron.left", label: "Back") { session?.goBack() }
                .disabled(!back).opacity(back ? 1 : 0.4)
            SheetCircle(symbol: "chevron.right", label: "Forward") { session?.goForward() }
                .disabled(!forward).opacity(forward ? 1 : 0.4)
            SheetCircle(symbol: "arrow.clockwise", label: "Reload") { session?.refresh() }
                .disabled(session == nil).opacity(session == nil ? 0.4 : 1)
            Spacer(minLength: 0)
            // Into the private tabs and back out; lit while they are the ones showing. Held,
            // it offers to close them.
            SheetCircle(symbol: "eye.slash.fill", label: isPrivate ? "Leave Private Browsing" : "Private Browsing", isOn: isPrivate) {
                withTransaction(BrowserModel.instant) {
                    if model.isPrivate { model.showRegular() } else { showsBookmarks = false; model.showPrivate() }
                }
            }
            .contextMenu {
                if model.privateWindow != nil {
                    Button("Close Private Tabs", systemImage: "xmark", role: .destructive) {
                        withTransaction(BrowserModel.instant) { model.closePrivate() }
                    }
                }
            }
            // The bookmarks in place of the tabs, and back, at once; lit while they show.
            if !isPrivate {
                SheetCircle(symbol: "bookmark", label: showsBookmarks ? "Show Tabs" : "Bookmarks",
                            isOn: showsBookmarks || bookmarkTargeted, accentWhenOn: true) {
                    var instant = Transaction(); instant.disablesAnimations = true
                    withTransaction(instant) { showsBookmarks.toggle() }
                }
                // A tab held and dragged here from the list moves into the bookmarks, as on the
                // Mac (owner, 2026-12-17: "Yes, add it"); its page ends.
                .dropDestination(for: String.self) { ids, _ in
                    let moving = ids.compactMap(UUID.init(uuidString:))
                    guard !moving.isEmpty else { return false }
                    tabs.moveToBookmarks(moving, in: model.regularWindow)
                    Haptics.tap()
                    return true
                } isTargeted: { bookmarkTargeted = $0 }
            }
            // A new tab on the side showing, private or not, at the far right.
            SheetCircle(symbol: "plus", label: isPrivate ? "New Private Tab" : "New Tab") {
                model.startNewTab(private: model.isPrivate)
            }
        }
        .padding(.horizontal, NookDesign.Spacing.rowPadding + NookDesign.Spacing.xs)
        .padding(.top, NookDesign.Spacing.xxl + NookDesign.Spacing.md)
        .padding(.bottom, NookDesign.Spacing.sm)
    }

    /// Over the blurred rows: Face ID only when this is pressed, and the way to end them.
    /// The ghost in the header leaves private browsing without unlocking.
    private var lockPanel: some View {
        VStack(spacing: NookDesign.Spacing.sm) {
            Button {
                Task { await model.unlockPrivate() }
            } label: {
                HStack(spacing: NookDesign.Spacing.sm) {
                    Glyph("faceid", size: NookDesign.Size.rowGlyph)
                    Text("Unlock")
                        .font(NookDesign.Font.body)
                }
                .foregroundStyle(Color.black)
                .padding(.horizontal, NookDesign.Spacing.xxl)
                .frame(height: NookDesign.Size.row)
                .background(NookDesign.Surface.film, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(BouncyPress(scale: 0.92))
            Button {
                withTransaction(BrowserModel.instant) { model.closePrivate() }
            } label: {
                Text("Close Private Tabs")
                    .font(NookDesign.Font.bodyRegular)
                    .foregroundStyle(.secondary)
                    .frame(height: NookDesign.Size.row)
                    .contentShape(Rectangle())
            }
            .buttonStyle(BouncyPress(scale: 0.96))
        }
    }

    /// No private tabs yet: one short line, nothing more. The lit ghost and the header's
    /// "Private" already say where this is.
    private var privateWelcome: some View {
        // Broken after "synced," so the two halves read as two balanced lines.
        Text("Nothing is saved or synced,\nand it locks when you leave.")
            .font(NookDesign.Font.bodyRegular)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, NookDesign.Spacing.xxl * 2)
            .padding(.top, NookDesign.Spacing.xxxl * 2)
            .frame(maxWidth: .infinity)
    }
}

/// One window's favorites and rows, the same the Mac's sidebar shows, in a list a long hold lifts a
/// row out of to move it: the others slide aside under it, and letting go drops it there.
/// A tab or a folder moves the same way, a folder with what is in it.
private struct TabListRows: View {
    let window: BrowserWindowState
    let onSelect: () -> Void
    /// Shows the bookmarks in place of the tabs; nil in private, which has none.
    var onBookmarks: (() -> Void)? = nil

    @Environment(TabsController.self) private var tabs
    /// What the rows draw as current once a row is tapped: the selection from before the tap,
    /// kept while the list closes, so nothing in it moves (`HeldTabSelection`).
    @State private var held: HeldTabSelection?
    /// How far the list is pulled down past its top, while a finger is on it.
    @State private var pull: CGFloat = 0
    /// A pull past its top this far, let go, closes the list as the grabber does (owner,
    /// 2026-12-17: "closeable by scrolling down from the top of the list of tabs").
    private static let closePull: CGFloat = 70

    var body: some View {
        if let spaceID = window.spaceID {
            // Pinned tabs and folders, synced, above a rule; this phone's own tabs below it, as
            // on the Mac (owner, 2026-12-15: "Yes, on the phone").
            let all = tabs.rows(space: spaceID).filter { $0.section == .pinned || $0.section == .tabs }
            // Pinned tabs and the open tabs fill the list; Shared with You and Bookmarks wait below
            // them, out of the rows that move, reached by scrolling or a swipe up to the full
            // height (owner, 2026-12-17: "show all of your pinned tabs up top, the tabs that
            // you're looking at actively, and then… bookmarks and things like that. At the
            // bottom").
            let shared = tabs.sharedFolder(in: spaceID)
            let isShared: (Row) -> Bool = { row in
                guard let shared else { return false }
                return row.item.id == shared.id || row.item.parent == .folder(itemID: shared.id)
            }
            let rows = all.filter { !isShared($0) }
            let sharedTabs = all.filter { isShared($0) && !$0.item.isFolder }
            ScrollViewReader { proxy in
            List {
                // No favorites (owner, 2026-12-15: "the favorites are still there… doesn't seem
                // accurate to what's on the desktop"), as the Mac since 2026-12-13. They stay in
                // the data and sync, hidden; `FavoritesGrid` stays in the code.
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    // A rule where pinned ends, since a pinned row and a tab row look alike.
                    let startsSection = index > 0 && rows[index - 1].section != row.section
                    rowView(row, spaceID: spaceID)
                        .padding(.leading, CGFloat(row.depth) * NookDesign.Spacing.folderIndent)
                        // Carried by the hold-and-drag, so the header's bookmark circle can take it.
                        .itemProvider { NSItemProvider(object: row.item.id.uuidString as NSString) }
                        .padding(.top, startsSection ? NookDesign.Spacing.md : 0)
                        .overlay(alignment: .top) {
                            if startsSection { Divider() }
                        }
                        .listRowInsets(EdgeInsets(
                            top: NookDesign.Spacing.rowGap / 2, leading: NookDesign.Spacing.rowPadding,
                            bottom: NookDesign.Spacing.rowGap / 2, trailing: NookDesign.Spacing.rowPadding))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        // Swiped from the right edge, a tab shows a close button of its own,
                        // neutral rather than red: closing a tab is ordinary, not a danger.
                        // Left to right pins a tab above the line, or unpins one, as the hold
                        // menu's Pin (owner, 2026-12-17: "Something needs to happen if you swipe
                        // it from left to right"). Private tabs have no pinned section.
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                            if !window.isIncognito {
                                if row.section == .pinned {
                                    Button { withAnimation(NookDesign.Motion.quick) { tabs.unpin(row.item.id) } } label: {
                                        Label("Unpin", systemImage: "pin.slash.fill").labelStyle(.iconOnly)
                                    }
                                    .tint(.gray)
                                } else if row.section == .tabs, row.depth == 0 {
                                    Button { withAnimation(NookDesign.Motion.quick) { tabs.pin(row.item.id, to: .pinned(spaceID: spaceID)) } } label: {
                                        Label("Pin", systemImage: "pin.fill").labelStyle(.iconOnly)
                                    }
                                    .tint(NookDesign.Surface.accent)
                                }
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            if !row.item.isFolder {
                                // Destructive, so a full swipe slides the row away; grey all the same.
                                Button(role: .destructive) {
                                    tabs.closeEverywhereAsking(row.item.id)
                                } label: {
                                    Label("Close Tab", systemImage: "xmark")
                                        .labelStyle(.iconOnly)
                                }
                                .tint(.gray)
                            }
                        }
                }
                .onMove { source, destination in
                    move(source, to: destination, rows: rows, spaceID: spaceID)
                }
                library(shared: shared, sharedTabs: sharedTabs, spaceID: spaceID, hasRowsAbove: !rows.isEmpty)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, 0)
            .environment(\.heldTabSelection, held)
            .environment(\.tabRowWillSelect, holdSelection)
            .contentMargins(.bottom, NookDesign.Spacing.xxxl, for: .scrollContent)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                -(geometry.contentOffset.y + geometry.contentInsets.top)
            } action: { _, now in
                pull = now
            }
            // Opens on the tab in front (owner, 2026-12-17: "I couldn't find the tab I'm currently
            // on"): its folders open and the list scrolls it to the top, the order untouched.
            .onAppear { revealCurrent(proxy) }
            .onScrollPhaseChange { old, new in
                // Let go past the mark: the list closes rather than springing back.
                if old == .interacting, new != .interacting, pull > Self.closePull {
                    Haptics.tap()
                    onSelect()
                }
            }
            }
        }
    }

    /// Shared with You: a filled row with its count in an accent circle, then its tabs while open,
    /// then a rule. An inbox for links from other apps; it goes when the last one closes.
    @ViewBuilder
    private func sharedSection(_ folder: Item, tabs sharedTabs: [Row], spaceID: UUID) -> some View {
        let count = tabs.children(of: .folder(itemID: folder.id)).filter { !$0.isFolder }.count
        SharedWithYouRow(count: count, isOpen: tabs.isOpen(folder: folder.id)) {
            withAnimation(NookDesign.Motion.fold) { tabs.toggleFolder(folder.id) }
        } clear: {
            tabs.clearShared(in: spaceID)
        }
        .listRowInsets(rowInsets)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .moveDisabled(true)
        .id(folder.id)
        ForEach(sharedTabs) { row in
            rowView(row, spaceID: spaceID)
                .listRowInsets(rowInsets)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .moveDisabled(true)
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button(role: .destructive) {
                        tabs.closeEverywhereAsking(row.item.id)
                    } label: {
                        Label("Close Tab", systemImage: "xmark")
                            .labelStyle(.iconOnly)
                    }
                    .tint(.gray)
                }
        }
    }

    /// Below the tabs, after a rule: Shared with You while it holds a link, then Bookmarks.
    @ViewBuilder
    private func library(shared: Item?, sharedTabs: [Row], spaceID: UUID, hasRowsAbove: Bool) -> some View {
        let hasShared = shared.map { !tabs.children(of: .folder(itemID: $0.id)).isEmpty } ?? false
        if hasShared || onBookmarks != nil {
            if hasRowsAbove {
                Rectangle()
                    .fill(NookDesign.Surface.hairline)
                    .frame(height: NookDesign.Size.hairlineWidth)
                    .frame(maxWidth: .infinity)
                    .listRowInsets(EdgeInsets(top: NookDesign.Spacing.md, leading: NookDesign.Spacing.rowPadding,
                                              bottom: NookDesign.Spacing.sm, trailing: NookDesign.Spacing.rowPadding))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .moveDisabled(true)
            }
            if let shared, hasShared {
                sharedSection(shared, tabs: sharedTabs, spaceID: spaceID)
            }
            if let onBookmarks {
                LibraryRow(symbol: "bookmark", title: "Bookmarks",
                           detail: tabs.children(of: .bookmarks(spaceID: spaceID)).count, action: onBookmarks)
                    .listRowInsets(rowInsets)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .moveDisabled(true)
            }
        }
    }

    private var rowInsets: EdgeInsets {
        EdgeInsets(top: NookDesign.Spacing.rowGap / 2, leading: NookDesign.Spacing.rowPadding,
                   bottom: NookDesign.Spacing.rowGap / 2, trailing: NookDesign.Spacing.rowPadding)
    }

    /// Opens every folder the tab in front sits in, then scrolls it to the list's top. A tab
    /// near the top already shows; the list cannot scroll past its own end.
    private func revealCurrent(_ proxy: ScrollViewProxy) {
        guard let current = tabs.selectedItemID(in: window) else { return }
        var id = current
        while case .folder(let folder)? = tabs.item(id)?.parent {
            if !tabs.isOpen(folder: folder) { tabs.openFolder(folder) }
            id = folder
        }
        // A shared tab shows under Shared with You's row, so the list stays at that row.
        let target = tabs.isShared(current) ? id : current
        // After the opened folders' rows are in the list.
        DispatchQueue.main.async {
            var instant = Transaction(); instant.disablesAnimations = true
            withTransaction(instant) { proxy.scrollTo(target, anchor: .top) }
        }
    }

    @ViewBuilder
    private func rowView(_ row: Row, spaceID: UUID) -> some View {
        if row.item.isFolder {
            TabFolderView(item: row.item, spaceID: spaceID)
        } else {
            SpaceTab(item: row.item, hasChildren: row.hasChildren)
                .simultaneousGesture(TapGesture().onEnded { onSelect() })
                // VoiceOver and Full Keyboard Access activate the row without the tap above:
                // they go to the tab and close the list too, never into a rename.
                .accessibilityAction {
                    holdSelection()
                    tabs.select(row.item.id, in: window)
                    onSelect()
                }
        }
    }

    /// Holds what the list shows as current before a tap moves it. If the list is still up a
    /// moment later (a press that became a scroll), it lets go and shows the real selection.
    private func holdSelection() {
        guard held == nil else { return }
        held = HeldTabSelection(id: tabs.selectedItemID(in: window))
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { held = nil }
    }

    /// The list's move, made in the tab tree: the row goes in front of the row it was let go
    /// over, in that row's folder or section, as a drop on the Mac does.
    private func move(_ source: IndexSet, to destination: Int, rows: [Row], spaceID: UUID) {
        guard let from = source.first, from < rows.count else { return }
        let target = destination < rows.count ? rows[destination] : rows.last
        guard let section = target?.section.parent(in: spaceID) else { return }
        withAnimation(NookDesign.Motion.quick) {
            tabs.drop(rows[from].item.id, section: section, rows: rows, index: destination, intoFolder: false)
        }
        Haptics.alignment()
    }
}

// MARK: - Tabs

private struct TabsPage: View {
    @Binding var contentHeight: CGFloat
    let onSettings: () -> Void

    @EnvironmentObject private var model: BrowserModel
    @Environment(TabsController.self) private var tabs
    @Environment(BrowserWindowState.self) private var window
    @Environment(\.dismiss) private var dismiss

    @State private var pageOpen = false
    /// With the bar gone the tabs are the tab view's, and this sheet is only the page's own:
    /// its tools and the favorites, under its own name, with nothing to switch between.
    /// The tabs are the deck now: this sheet is what can be done to the page in front.
    private let dotOnly = true
    /// Set once, as the page appears, when the Menu was asked for its tools.
    private func openToolsIfAsked() {
        guard model.opensPageTools else { return }
        model.opensPageTools = false
        pageOpen = true
    }
    @State private var headHeight: CGFloat = 0
    @State private var bodyHeight: CGFloat = 0

    private var spaceID: UUID? { window.spaceID }

    /// Something was chosen: the sheet goes, and the tab overview behind it if that is up.
    private func done() {
        model.showsSwitcher = false
        model.sheet = nil
    }
    private var session: PageSession? { tabs.selectedSession(in: window) }

    var body: some View {
        ScrollView {
            if let spaceID {
                VStack(alignment: .leading, spacing: NookDesign.Spacing.lg) {
                    if let session {
                        Fold(isOpen: pageOpen || dotOnly) { pageTools(session) }
                    }
                    if !dotOnly {
                        TabSheetRows(
                            spaceID: spaceID,
                            tailHeight: OtherDevicesRows.devices(in: tabs).isEmpty
                                ? NookDesign.Size.dropTail : NookDesign.Size.row,
                            isLazy: false
                        ) { done() }
                    }
                    if !dotOnly {
                        OtherDevicesRows { done() }
                    }
                }
                .padding(.horizontal, NookDesign.Spacing.rowPadding)
                .padding(.top, NookDesign.Spacing.md)
                .padding(.bottom, NookDesign.Spacing.xxl)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bodyHeight = $0 }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .onAppear(perform: openToolsIfAsked)
        .onChange(of: headHeight + bodyHeight, initial: true) { _, _ in
            // Until both parts have been measured there is nothing true to report.
            guard headHeight > 0, bodyHeight > 0 else { return }
            contentHeight = headHeight + bodyHeight
        }
        .safeAreaBar(edge: .top) { header }
        // VoiceOver's scrub and a keyboard's Escape close it too.
        .accessibilityAction(.escape) { model.sheet = nil }
        .onKeyPress(.escape) {
            model.sheet = nil
            return .handled
        }
    }

    /// The same head Settings has: the page's name, large, then where to go and the way out.
    private var header: some View {
        HStack(spacing: NookDesign.Spacing.lg) {
            Text(dotOnly ? "This Page" : "Menu")
                .font(NookDesign.Font.titleLarge)
                .lineLimit(1)
                .fixedSize()
            Spacer(minLength: 0)
            // Four circles beside the title fit one line only a little closer together.
            HStack(spacing: NookDesign.Spacing.md) {
            if !dotOnly {
                // The tabs as pictures, for when the list is not the way to find one.
                SheetCircle(symbol: "square.on.square", label: "Tab View") {
                    model.sheet = nil
                    withAnimation(NookDesign.Motion.bouncy) { model.showSwitcher() }
                }
                SheetCircle(symbol: "ellipsis", label: "This Page", isOn: pageOpen) {
                    withAnimation(NookDesign.Motion.bouncy) { pageOpen.toggle() }
                }
                    .disabled(session == nil)
            }
            if let session {
                SheetCircle(symbol: "arrow.clockwise", label: "Reload") {
                    session.refresh()
                    done()
                }
            }
            // History, beside Settings (owner, 2026-12-15); private tabs keep none.
            if !model.isPrivate {
                SheetCircle(symbol: "clock.arrow.circlepath", label: "History") { model.present(.history) }
            }
            SheetCircle(symbol: "gearshape.fill", label: "Settings", action: onSettings)
            // Back at the owner's word (2026-12-15), after a build without it.
            SheetCircle(symbol: "xmark", label: "Close") { model.sheet = nil }
            }
        }
        .padding(.horizontal, NookDesign.Spacing.rowPadding + NookDesign.Spacing.xs)
        // Clears the grabber, with room to breathe under it.
        .padding(.top, NookDesign.Spacing.xxl + NookDesign.Spacing.md)
        .padding(.bottom, NookDesign.Spacing.sm)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headHeight = $0 }
    }

    /// Translate has choices of its own, so its tile opens a menu: into the reader's language
    /// on this iPhone, or back to the original. Nothing leaves the phone.
    private func translateTile(_ session: PageSession) -> some View {
        Menu {
            Section("Translated on This iPhone") {
                if session.isTranslated {
                    Button("Show Original", systemImage: "arrow.uturn.backward") {
                        session.showOriginal()
                        done()
                    }
                } else {
                    Button("Translate to \(PageSession.translationTargetName)", systemImage: "translate") {
                        session.toggleTranslation()
                        done()
                    }
                }
            }
        } label: {
            ToolTile(symbol: "translate", title: session.isTranslated ? "Translated" : "Translate")
        }
        .menuStyle(.button)
        .buttonStyle(BouncyPress(scale: 0.94))
        .disabled(!session.canTranslate)
        .opacity(session.canTranslate ? 1 : 0.4)
    }

    /// Bookmarks the page in the space's bookmarks, or takes it out; lit while it is there.
    /// Private pages are never bookmarked.
    private func bookmarkTile(_ session: PageSession) -> some View {
        let marked = tabs.bookmark(for: session.url, in: window) != nil
        return Button {
            tabs.toggleBookmark(url: session.url, title: session.title, in: window)
            model.flash(marked ? "Bookmark removed." : "Bookmarked.")
            done()
        } label: {
            ToolTile(symbol: marked ? "bookmark.fill" : "bookmark", title: marked ? "Bookmarked" : "Bookmark", isOn: marked)
        }
        .buttonStyle(BouncyPress(scale: 0.94))
        .disabled(session.isPrivate)
        .opacity(session.isPrivate ? 0.4 : 1)
    }

    /// What can be done to the page in front: Find, Share, Translate and Bookmark as a row of tiles,
    /// then Zoom and the blocker, so the whole sheet fits without a scroll; Reload is a
    /// circle in the header.
    private func pageTools(_ session: PageSession) -> some View {
        VStack(spacing: NookDesign.Spacing.md) {
            HStack(spacing: NookDesign.Spacing.md) {
                Button {
                    model.isFinding = true
                    done()
                } label: {
                    ToolTile(symbol: "magnifyingglass", title: "Find")
                }
                .buttonStyle(BouncyPress(scale: 0.94))
                Button {
                    done()
                    // Once the Menu has gone, so the share sheet rises over the page.
                    Task {
                        try? await Task.sleep(for: .seconds(0.25))
                        model.sharePage(session)
                    }
                } label: {
                    ToolTile(symbol: "square.and.arrow.up", title: "Share")
                }
                .buttonStyle(BouncyPress(scale: 0.94))
                translateTile(session)
                bookmarkTile(session)
            }
            PageTools(session: session) { done() }
        }
    }

}

/// The rest of what can be done to the page in front, unfolded under the tools.
private struct PageTools: View {
    let session: PageSession
    let onDone: () -> Void

    @EnvironmentObject private var model: BrowserModel

    @State private var zoom: Double = 1
    @State private var blocksHere = true
    @State private var lockedDown = false
    @State private var forgetting = false

    private var host: String? { session.url.host() }

    var body: some View {
        SheetCard {
            zoomRow
            // One switch for every protection on this site: the blocker, fingerprinting
            // protection and link filtering (`PageSession.protectionsTurnedOff`). Private tabs
            // always protect, and their hosts are never written to the allowlist.
            if let host, !session.isPrivate {
                SheetRule()
                // A SheetRow, so its glyph and title line up with Zoom and Forget This Site.
                SheetRow(symbol: "shield.lefthalf.filled", title: "Protections Here") {
                    Toggle("Protections Here", isOn: $blocksHere)
                        .labelsHidden()
                        .toggleStyle(NookSwitchToggleStyle(tint: NookDesign.Surface.accent))
                }
                .onChange(of: blocksHere) { _, blocks in
                    guard blocks == model.blocker.isDomainAllowed(host) else { return }
                    model.blocker.allowDomain(host, allowed: !blocks)
                }
                SheetRule()
                // Apple's Lockdown rules for this site only (`PageSession.applyProtection`): for
                // a site worth hardening, such as a bank or webmail, at some cost to how it looks.
                SheetRow(symbol: "lock.fill", title: "Lockdown Here") {
                    Toggle("Lockdown Here", isOn: $lockedDown)
                        .labelsHidden()
                        .toggleStyle(NookSwitchToggleStyle(tint: NookDesign.Surface.accent))
                }
                .onChange(of: lockedDown) { _, on in
                    guard on != model.settings.lockdown(for: host) else { return }
                    model.settings.setLockdown(on, for: host)
                    // The mode is chosen per navigation, so it takes hold on the next load.
                    session.refresh()
                }
                SheetRule()
                row("flame", "Forget This Site") { forgetting = true }
                    .confirmationDialog(
                        "Forget \(Self.siteName(host))?", isPresented: $forgetting, titleVisibility: .visible
                    ) {
                        Button("Forget This Site", role: .destructive) { forget(host) }
                    } message: {
                        Text("Its cookies, storage and history go, so you are signed out there, and this tab closes.")
                    }
            }
        }
        .onAppear {
            zoom = PageZoom.level(for: host)
            blocksHere = !model.blocker.isDomainAllowed(host)
            lockedDown = model.settings.lockdown(for: host)
        }
    }

    private var zoomRow: some View {
        HStack(spacing: NookDesign.Spacing.lg) {
            glyph("plus.magnifyingglass")
            Text("Zoom")
                .font(NookDesign.Font.title)
                .lineLimit(1)
            Spacer(minLength: 0)
            SheetCircle(symbol: "minus", label: "Zoom Out") { setZoom(zoom - 0.1) }
            Button {
                setZoom(1)
            } label: {
                Text("\(Int((zoom * 100).rounded()))%")
                    .font(NookDesign.Font.secondary)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(minWidth: NookDesign.Size.row + NookDesign.Spacing.md)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Reset Zoom")
            SheetCircle(symbol: "plus", label: "Zoom In") { setZoom(zoom + 0.1) }
        }
        .padding(.horizontal, 20)
        .frame(height: 64)
    }

    /// After DuckDuckGo's Fire Button, for one site: its data in every space and its history
    /// (`TabsController.forgetSite`), then the tab, whose page still holds the site in memory.
    private func forget(_ host: String) {
        let tabs = model.tabs, itemID = session.itemID, name = Self.siteName(host)
        onDone()
        Task {
            await tabs.forgetSite(host)
            tabs.close(itemID)
            model.flash("Forgot \(name).")
        }
    }

    /// The host as people say it, without "www.".
    private static func siteName(_ host: String) -> String {
        host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    private func setZoom(_ value: Double) {
        let level = min(max((value * 10).rounded() / 10, PageZoom.range.lowerBound), PageZoom.range.upperBound)
        zoom = level
        // A private page's host is not kept: its zoom lasts only while it is open.
        if !session.isPrivate { PageZoom.remember(level, for: host) }
        PageZoom.apply(level, to: session.webView)
    }

    private func row(_ symbol: String, _ title: String, checked: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            SheetRow(symbol: symbol, title: title) {
                if checked {
                    Glyph("checkmark", size: NookDesign.Size.rowGlyph)
                        .foregroundStyle(NookDesign.Surface.accent)
                }
            }
        }
        .buttonStyle(BouncyPress(scale: 0.97))
    }

    private func glyph(_ symbol: String) -> some View {
        Glyph(symbol, size: 21)
            .foregroundStyle(.secondary)
            .frame(width: 28)
    }
}

/// One of the page's quick tools: a chunky tile, glyph over a short name, a quarter of the row.
private struct ToolTile: View {
    let symbol: String
    let title: String
    /// Lit in the accent while what it does is in effect, as a bookmarked page's Bookmark tile.
    var isOn = false

    var body: some View {
        VStack(spacing: NookDesign.Spacing.sm) {
            Glyph(symbol, size: 21)
                .foregroundStyle(isOn ? AnyShapeStyle(NookDesign.Surface.accent) : AnyShapeStyle(.secondary))
                .frame(height: 28)
            Text(title)
                .font(NookDesign.Font.caption)
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 84)
        .background(NookDesign.Surface.raised, in: NookDesign.Radius.shape(SheetCardMetrics.radius - 8))
        .contentShape(NookDesign.Radius.shape(SheetCardMetrics.radius - 8))
    }
}

/// A sheet's round header button: a filled circle a step above the sheet, bold glyph.
struct SheetCircle: View {
    let symbol: String
    let label: String
    /// The chosen state of a button that switches something on: the film's colours, dark glyph.
    var isOn = false
    /// Lit in the accent instead of the film, as the Bookmark tile and the Mac's bookmarks
    /// button are. The film stays the private ghost's.
    var accentWhenOn = false
    let action: () -> Void
    @Environment(\.nookPrivateSurfaces) private var isPrivate

    private var film: Bool { isOn && !accentWhenOn }

    var body: some View {
        Button(action: action) {
            Glyph(symbol, size: NookDesign.Size.rowGlyph)
                .foregroundStyle(film ? AnyShapeStyle(Color.black)
                                 : isOn ? AnyShapeStyle(NookDesign.Surface.accent) : AnyShapeStyle(.secondary))
                .frame(width: NookDesign.Size.row, height: NookDesign.Size.row)
                .background(film ? AnyShapeStyle(NookDesign.Surface.film) : AnyShapeStyle(NookDesign.Surface.roundButton(private: isPrivate)), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(BouncyPress(scale: 0.86))
        .accessibilityLabel(label)
    }
}

/// Shared with You's row atop the tab list, as the Mac's: tab-sized, on a plate even at rest,
/// the count in an accent circle like a notification, a chevron that folds it. Held, it clears.
private struct SharedWithYouRow: View {
    let count: Int
    let isOpen: Bool
    let toggle: () -> Void
    let clear: () -> Void
    @Environment(\.nookPrivateSurfaces) private var isPrivate

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: NookDesign.Spacing.md) {
                Image(systemName: "shared.with.you")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: NookDesign.Size.favicon)
                Text("Shared with You")
                    .font(NookDesign.Tab.font)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Text(verbatim: "\(count)")
                    .font(NookDesign.Font.allo(13, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .frame(minWidth: 22, minHeight: 22)
                    .background(NookDesign.Surface.accent, in: Capsule())
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
                    .frame(width: 22)
            }
            .padding(.horizontal, NookDesign.Spacing.rowPadding)
            .frame(height: NookDesign.Tab.height)
            .background(NookDesign.Surface.selection(private: isPrivate),
                        in: NookDesign.Radius.shape(NookDesign.Tab.radius))
            .contentShape(Rectangle())
        }
        .buttonStyle(BouncyPress(scale: 0.98))
        .contextMenu {
            Button("Clear Shared with You", systemImage: "xmark", role: .destructive, action: clear)
        }
        .accessibilityLabel(isOpen ? "Hide Shared with You" : "Show Shared with You")
        .accessibilityValue("\(count)")
    }
}

/// A row under the tabs that goes somewhere, as Bookmarks: a glyph, the title, a quiet count and
/// a chevron, plain like a tab row.
private struct LibraryRow: View {
    let symbol: String
    let title: String
    let detail: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: NookDesign.Spacing.md) {
                Glyph(symbol, size: NookDesign.Size.rowGlyph)
                    .foregroundStyle(.secondary)
                    .frame(width: NookDesign.Size.favicon)
                Text(title)
                    .font(NookDesign.Tab.font)
                    .foregroundStyle(.primary)
                Spacer(minLength: 0)
                if detail > 0 {
                    Text(verbatim: "\(detail)")
                        .font(NookDesign.Font.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .frame(width: 22)
            }
            // Flush with the tab rows above it, which sit at the list's edge with no plate.
            .padding(.trailing, NookDesign.Spacing.rowPadding)
            .frame(height: NookDesign.Tab.height)
            .contentShape(Rectangle())
        }
        .buttonStyle(BouncyPress(scale: 0.98))
    }
}
