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
            } else {
                TabListRows(window: model.regularWindow, onSelect: close)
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
            // Reload closes the list so the page shows reloading (owner, 2026-12-18: "it should
            // push the tabs menu down and show the page"); Back and Forward keep it open.
            SheetCircle(symbol: "arrow.clockwise", label: "Reload") { session?.refresh(); close() }
                .disabled(session == nil).opacity(session == nil ? 0.4 : 1)
            Spacer(minLength: 0)
            // Into the private tabs and back out; lit while they are the ones showing. Held,
            // it offers to close them.
            SheetCircle(symbol: "eye.slash.fill", label: isPrivate ? "Leave Private Browsing" : "Private Browsing", isOn: isPrivate) {
                withTransaction(BrowserModel.instant) {
                    if model.isPrivate { model.showRegular() } else { model.showPrivate() }
                }
            }
            .contextMenu {
                if model.privateWindow != nil {
                    Button("Close Private Tabs", systemImage: "xmark", role: .destructive) {
                        withTransaction(BrowserModel.instant) { model.closePrivate() }
                    }
                }
            }
            // No bookmark circle: the bookmarks are the list's top rows, as at the top of the
            // Mac's sidebar (owner, 2026-12-18: "Match the iPhone").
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

    @Environment(TabsController.self) private var tabs
    /// What the rows draw as current once a row is tapped: the selection from before the tap,
    /// kept while the list closes, so nothing in it moves (`HeldTabSelection`).
    @State private var held: HeldTabSelection?
    /// How far the list is pulled down past its top, while a finger is on it.
    @State private var pull: CGFloat = 0
    /// Whether the bookmarks show in full. Closed by default (owner, 2026-12-19: "The bookmarks
    /// should stay closed by default"); closed, only the bookmark in front shows.
    @AppStorage("phone.bookmarksSectionOpen") private var bookmarksOpen = false
    /// A section mid-fold is drawn as one row whose height closes over its rows, as a folder's
    /// would (owner, 2026-12-19: "closing it hides things with the height of the folder so its
    /// natural"); nil when still, else how far open it is drawn, 0 to 1. The List's own removal
    /// faded the rows over the ones below, and hiding them first emptied the folder before it shut.
    @State private var bookmarksFold: CGFloat?
    /// Each row's own height as drawn (a folder's is not a tab's), read from the rows on screen
    /// and from a fold's rows, so a fold takes exactly the room the real rows do: a guess a few
    /// points off made the rows below jump as the real rows came back.
    @State private var rowHeights: [UUID: CGFloat] = [:]
    @State private var sharedFold: CGFloat?
    /// A pull past its top this far, let go, closes the list as the grabber does (owner,
    /// 2026-12-17: "closeable by scrolling down from the top of the list of tabs").
    private static let closePull: CGFloat = 70

    var body: some View {
        if let spaceID = window.spaceID {
            // As the Mac's sidebar (owner, 2026-12-18: "Match the iPhone"): the bookmarks under
            // their name, live rows that open in place and sync; a rule; Shared with You while it
            // holds links, and a rule; then this phone's tabs. Pinned tabs fold into the
            // bookmarks at launch; any still pinned show above the tabs until then.
            let all = tabs.rows(space: spaceID)
            let allBookmarks = window.isIncognito ? [] : all.filter { $0.section == .bookmarks }
            // Closed, the bookmarks show only the one in front, if a bookmark is.
            let current = (held?.id).flatMap { $0 } ?? tabs.selectedItemID(in: window)
            let bookmarkRows = bookmarksOpen ? allBookmarks : allBookmarks.filter { $0.item.id == current }
            let shared = tabs.sharedFolder(in: spaceID)
            let isShared: (Row) -> Bool = { row in
                guard let shared else { return false }
                return row.item.id == shared.id || row.item.parent == .folder(itemID: shared.id)
            }
            let rows = all.filter { !isShared($0) && $0.section != .bookmarks }
            let sharedTabs = all.filter { isShared($0) && !$0.item.isFolder }
            let hasShared = shared.map { !tabs.children(of: .folder(itemID: $0.id)).isEmpty } ?? false
            ScrollViewReader { proxy in
            List {
                // No favorites (owner, 2026-12-15: "the favorites are still there… doesn't seem
                // accurate to what's on the desktop"), as the Mac since 2026-12-13. They stay in
                // the data and sync, hidden; `FavoritesGrid` stays in the code.
                if !allBookmarks.isEmpty {
                    bookmarksTitle(spaceID: spaceID, rows: allBookmarks,
                                   keep: allBookmarks.firstIndex { $0.item.id == current })
                    if bookmarksFold == nil {
                    ForEach(bookmarkRows) { row in
                        rowView(row, spaceID: spaceID)
                            .modifier(MeasureRow(id: row.id, heights: $rowHeights))
                            .padding(.leading, bookmarksOpen ? CGFloat(row.depth) * NookDesign.Spacing.folderIndent : 0)
                            .listRowInsets(rowInsets)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            // Left to right takes a bookmark down to the tabs, page and all.
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                if row.depth == 0 {
                                    Button { withAnimation(NookDesign.Motion.quick) { tabs.unpin(row.item.id) } } label: {
                                        Label("Move to Tabs", systemImage: "arrow.down.to.line").labelStyle(.iconOnly)
                                    }
                                    .tint(.gray)
                                }
                            }
                            .moveDisabled(!bookmarksOpen)
                            // From the right, Close ends the page a bookmark shows and keeps the
                            // bookmark; Delete Bookmark is in its hold menu.
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                if !row.item.isFolder, tabs.session(for: row.item.id) != nil {
                                    Button {
                                        tabs.closeAsking(row.item.id)
                                    } label: {
                                        Label("Close", systemImage: "xmark").labelStyle(.iconOnly)
                                    }
                                    .tint(.gray)
                                }
                            }
                    }
                    .onMove { source, destination in
                        move(source, to: destination, rows: bookmarkRows, spaceID: spaceID)
                    }
                    }
                    rule
                }
                if let shared, hasShared {
                    sharedSection(shared, tabs: sharedTabs, spaceID: spaceID)
                    rule
                }
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    // A rule where pinned ends, since a pinned row and a tab row look alike.
                    let startsSection = index > 0 && rows[index - 1].section != row.section
                    rowView(row, spaceID: spaceID)
                        .padding(.leading, CGFloat(row.depth) * NookDesign.Spacing.folderIndent)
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
                        // Left to right bookmarks a tab: it moves up into the bookmarks, page and
                        // all, as pinning did (owner, 2026-12-17: "Something needs to happen if you
                        // swipe it from left to right"). Private tabs have no bookmarks.
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                            if !window.isIncognito {
                                if row.section == .pinned {
                                    Button { withAnimation(NookDesign.Motion.quick) { tabs.unpin(row.item.id) } } label: {
                                        Label("Unpin", systemImage: "pin.slash.fill").labelStyle(.iconOnly)
                                    }
                                    .tint(.gray)
                                } else if row.section == .tabs, row.depth == 0 {
                                    Button { withAnimation(NookDesign.Motion.quick) { tabs.pin(row.item.id, to: .bookmarks(spaceID: spaceID)) } } label: {
                                        Label("Bookmark", systemImage: "bookmark.fill").labelStyle(.iconOnly)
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
            // on"). Since 2026-12-19 it is first among the tabs (`showTabList`) and the bookmarks
            // start closed, so the list opens at its top; only a shared tab needs its folder open.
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
        // Mid-fold its rows ride in the header's own row, under it (`foldRows`).
        VStack(spacing: 0) {
            SharedWithYouRow(count: count, isOpen: tabs.isOpen(folder: folder.id)) {
                guard sharedFold == nil else { return }
                fold(opening: !tabs.isOpen(folder: folder.id), set: { sharedFold = $0 }) { tabs.toggleFolder(folder.id) }
            } clear: {
                tabs.clearShared(in: spaceID)
            }
            if let open = sharedFold {
                Color.clear.frame(height: NookDesign.Spacing.rowGap / 2)
                foldRows(sharedTabs, progress: open, keep: nil, indents: false, spaceID: spaceID)
            }
        }
        .listRowInsets(sharedFold == nil ? rowInsets : EdgeInsets(
            top: NookDesign.Spacing.rowGap / 2, leading: NookDesign.Spacing.rowPadding,
            bottom: 0, trailing: NookDesign.Spacing.rowPadding))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .moveDisabled(true)
        .id(folder.id)
        if sharedFold == nil {
        ForEach(sharedTabs) { row in
            rowView(row, spaceID: spaceID)
                .modifier(MeasureRow(id: row.id, heights: $rowHeights))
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
    }

    /// The bookmarks' quiet name over their rows, as on the Mac, with a chevron at the right; a
    /// tap folds them. Held, it makes a folder.
    private func bookmarksTitle(spaceID: UUID, rows: [Row], keep: Int?) -> some View {
        VStack(spacing: 0) {
        Button {
            guard bookmarksFold == nil else { return }
            fold(opening: !bookmarksOpen, set: { bookmarksFold = $0 }) { bookmarksOpen.toggle() }
        } label: {
            HStack {
                Text("Bookmarks")
                    .font(NookDesign.Font.allo(13, weight: .medium))
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .rotationEffect(.degrees(90 * (bookmarksFold ?? (bookmarksOpen ? 1 : 0))))
            }
            .foregroundStyle(.tertiary)
            .padding(.leading, NookDesign.Spacing.sm)
            .padding(.trailing, NookDesign.Spacing.md)
            .padding(.vertical, NookDesign.Spacing.sm)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(bookmarksOpen ? "Open" : "Closed")
            .contextMenu {
                Button("New Folder", systemImage: "folder.badge.plus") {
                    if let id = tabs.newBookmarkFolder(in: window) {
                        bookmarksOpen = true
                        tabs.setFolder(id, open: true)
                    }
                }
            }
            .accessibilityAddTraits(.isHeader)
            // Mid-fold the bookmarks ride in this row, under the title (`foldRows`).
            if let open = bookmarksFold {
                Color.clear.frame(height: NookDesign.Spacing.xs)
                foldRows(rows, progress: open, keep: keep, indents: true, spaceID: spaceID)
            }
        }
            .listRowInsets(EdgeInsets(top: NookDesign.Spacing.xs, leading: NookDesign.Spacing.rowPadding,
                                      bottom: bookmarksFold == nil ? NookDesign.Spacing.xs : 0,
                                      trailing: NookDesign.Spacing.rowPadding))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .moveDisabled(true)
    }

    /// Folds a section as a folder closes: its rows are drawn in its header's row (`foldRows`), drawn as they
    /// were, whose height then shuts over them while the rows below rise with its edge; settled,
    /// the real rows are back. Opening runs the same the other way. Each display frame sets the
    /// height with no animation, so the List lays everything out at that height at once; left
    /// to animate, the List moved the rows below on its own clock and they trailed the edge.
    /// `settle` flips the section's open state: first when opening, so the rows exist, last
    /// when closing.
    private func fold(opening: Bool, set: @escaping (CGFloat?) -> Void, settle: @escaping () -> Void) {
        var instant = Transaction(); instant.disablesAnimations = true
        withTransaction(instant) {
            set(opening ? 0 : 1)
            if opening { settle() }
        }
        let duration = 0.22
        FrameTicker.run { elapsed in
            let t = min(1, elapsed / duration)
            // Quick to start and soft to land, as `Motion.fold`'s smooth curve.
            let eased = 1 - pow(1 - t, 3)
            withTransaction(instant) {
                if t < 1 {
                    set(opening ? eased : 1 - eased)
                } else {
                    if !opening { settle() }
                    set(nil)
                }
            }
            return t < 1
        }
    }

    /// A folding section's rows, drawn in its header's List row: laid out as the real rows are,
    /// clipped to a height that runs between all of them and what stays when closed (the row in
    /// `keep`, which slides up to the top as the rest are covered, or nothing). A List row of
    /// their own would not shrink below about a row's height, so the close ended in a jump.
    private func foldRows(_ rows: [Row], progress: CGFloat, keep: Int?, indents: Bool, spaceID: UUID) -> some View {
        // A row not yet drawn counts as a tab row until its first frame here measures it.
        let steps = rows.map { (rowHeights[$0.id] ?? NookDesign.Tab.height) + NookDesign.Spacing.rowGap }
        let full = steps.reduce(0, +)
        let rest: CGFloat = keep.map { steps[$0] } ?? 0
        let shift = steps.prefix(keep ?? 0).reduce(0, +)
        return VStack(spacing: 0) {
            ForEach(rows) { row in
                rowView(row, spaceID: spaceID)
                    .modifier(MeasureRow(id: row.id, heights: $rowHeights))
                    .padding(.leading, indents ? CGFloat(row.depth) * NookDesign.Spacing.folderIndent : 0)
                    .padding(.vertical, NookDesign.Spacing.rowGap / 2)
            }
        }
        .modifier(FoldClip(progress: progress, full: full, rest: rest, shift: shift))
        .allowsHitTesting(false)
    }

    /// A line between sections, with room either side.
    private var rule: some View {
        Rectangle()
            .fill(NookDesign.Surface.hairline)
            .frame(height: NookDesign.Size.hairlineWidth)
            .frame(maxWidth: .infinity)
            .listRowInsets(EdgeInsets(top: NookDesign.Spacing.md, leading: NookDesign.Spacing.rowPadding,
                                      bottom: NookDesign.Spacing.md, trailing: NookDesign.Spacing.rowPadding))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .moveDisabled(true)
    }

    private var rowInsets: EdgeInsets {
        EdgeInsets(top: NookDesign.Spacing.rowGap / 2, leading: NookDesign.Spacing.rowPadding,
                   bottom: NookDesign.Spacing.rowGap / 2, trailing: NookDesign.Spacing.rowPadding)
    }

    /// Opens Shared with You when the tab in front is in it. A tab in front is first among the
    /// tabs and a bookmark shows under the closed Bookmarks, so either is already in sight;
    /// with the bookmarks open, the list scrolls to the tab.
    private func revealCurrent(_ proxy: ScrollViewProxy) {
        guard let current = tabs.selectedItemID(in: window) else { return }
        guard tabs.isShared(current) || (bookmarksOpen && tabs.item(current)?.parent == .tabs(spaceID: window.spaceID ?? UUID())) else { return }
        var id = current
        while case .folder(let folder)? = tabs.item(id)?.parent {
            if !tabs.isOpen(folder: folder) { tabs.openFolder(folder) }
            id = folder
        }
        // With the bookmarks closed everything above is one short label: stay at the top.
        guard bookmarksOpen else { return }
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

/// Keeps a row's drawn height in `heights` under its id, for `foldRows`.
private struct MeasureRow: ViewModifier {
    let id: UUID
    @Binding var heights: [UUID: CGFloat]

    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
            if height > 0, heights[id] != height { heights[id] = height }
        }
    }
}

/// A folding section's clip at `progress` (0 closed, 1 open): its rows laid out whole, slid up
/// by `shift` as it closes, and cut to a height between `rest` and all of them.
private struct FoldClip: ViewModifier {
    let progress: CGFloat
    let full: CGFloat
    let rest: CGFloat
    let shift: CGFloat

    func body(content: Content) -> some View {
        content
            .frame(height: full, alignment: .top)
            .offset(y: -shift * (1 - progress))
            .frame(height: rest + (full - rest) * progress, alignment: .top)
            .clipped()
    }
}

/// Calls `tick` with the time since it started on every display frame until it returns false.
/// The display link keeps its target, so the ticker lives exactly as long as it runs.
private final class FrameTicker: NSObject {
    private let tick: (CFTimeInterval) -> Bool
    private var start: CFTimeInterval?

    private init(_ tick: @escaping (CFTimeInterval) -> Bool) { self.tick = tick }

    static func run(_ tick: @escaping (CFTimeInterval) -> Bool) {
        let ticker = FrameTicker(tick)
        let link = CADisplayLink(target: ticker, selector: #selector(step))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
    }

    @objc private func step(_ link: CADisplayLink) {
        let now = link.targetTimestamp
        let start = self.start ?? link.timestamp
        self.start = start
        if !tick(now - start) { link.invalidate() }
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
            // No Reload: the tab list's header has it (owner, 2026-12-18).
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

    /// What can be done to the page in front, kept to the minimum (owner, 2026-12-18: "Find,
    /// share, and translate can be tab style settings under zoom"): one card of Zoom, then
    /// Find, Share and Translate as rows. Reload is the tab list's; Bookmark, Protections Here,
    /// Lockdown Here and Forget This Site left it the same day.
    private func pageTools(_ session: PageSession) -> some View {
        PageTools(session: session) { done() }
    }

}

/// The page's card: Zoom, then Find, Share and Translate.
private struct PageTools: View {
    let session: PageSession
    let onDone: () -> Void

    @EnvironmentObject private var model: BrowserModel

    @State private var zoom: Double = 1

    private var host: String? { session.url.host() }

    var body: some View {
        SheetCard {
            zoomRow
            SheetRule()
            row("magnifyingglass", "Find") {
                model.isFinding = true
                onDone()
            }
            SheetRule()
            row("square.and.arrow.up", "Share") {
                onDone()
                // Once the sheet has gone, so the share sheet rises over the page.
                Task {
                    try? await Task.sleep(for: .seconds(0.25))
                    model.sharePage(session)
                }
            }
            SheetRule()
            translateRow
        }
        .onAppear { zoom = PageZoom.level(for: host) }
    }

    /// Translate has choices of its own, so its row opens a menu: into the reader's language
    /// on this iPhone, or back to the original. Nothing leaves the phone.
    private var translateRow: some View {
        Menu {
            Section("Translated on This iPhone") {
                if session.isTranslated {
                    Button("Show Original", systemImage: "arrow.uturn.backward") {
                        session.showOriginal()
                        onDone()
                    }
                } else {
                    Button("Translate to \(PageSession.translationTargetName)", systemImage: "translate") {
                        session.toggleTranslation()
                        onDone()
                    }
                }
            }
        } label: {
            SheetRow(symbol: "translate", title: session.isTranslated ? "Show Original" : "Translate")
        }
        .menuStyle(.button)
        .buttonStyle(BouncyPress(scale: 0.97))
        .disabled(!session.canTranslate)
        .opacity(session.canTranslate ? 1 : 0.4)
    }

    private var zoomRow: some View {
        HStack(spacing: NookDesign.Spacing.lg) {
            Glyph("plus.magnifyingglass", size: 21)
                .foregroundStyle(.secondary)
                .frame(width: 28)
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
        .padding(.horizontal, SheetRow<EmptyView>.inset)
        .frame(height: SheetRow<EmptyView>.height)
    }

    private func setZoom(_ value: Double) {
        let level = min(max((value * 10).rounded() / 10, PageZoom.range.lowerBound), PageZoom.range.upperBound)
        zoom = level
        // A private page's host is not kept: its zoom lasts only while it is open.
        if !session.isPrivate { PageZoom.remember(level, for: host) }
        PageZoom.apply(level, to: session.webView)
    }

    private func row(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            SheetRow(symbol: symbol, title: title)
        }
        .buttonStyle(BouncyPress(scale: 0.97))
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
