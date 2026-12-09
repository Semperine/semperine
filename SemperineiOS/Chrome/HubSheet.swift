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
    static let listShare: CGFloat = 0.6

    static func expectedHeight(_ page: ChromeSheet?) -> CGFloat {
        page == .list ? UIScreen.main.bounds.height * listShare
            : page == .settings ? lastSettingsHeight : min(lastMenuHeight, menuCap)
    }

    /// What the page in front asks for: the list of tabs has no height of its own.
    private var wanted: CGFloat? {
        page == .list ? nil : page == .settings ? settingsHeight : min(menuHeight, Self.menuCap)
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
                SettingsPage(onBack: { turn(to: .tabs) }, contentHeight: $settingsHeight)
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
        .onChange(of: model.sheet) { _, sheet in
            guard let sheet else { return }
            lastPage = sheet
            detent = sheet == .settings ? .height(settingsHeight) : .medium
        }
        .onChange(of: settingsHeight) { _, height in
            // More unfolding makes the page taller; the sheet follows it.
            if page == .settings, detent != .large { detent = .height(height) }
        }
    }

    private func turn(to page: ChromeSheet) {
        withAnimation(NookDesign.Motion.bouncy) { model.present(page) }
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
        .animation(BrowserModel.privateMotion, value: locked)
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

    private var header: some View {
        HStack(spacing: NookDesign.Spacing.lg) {
            Text(isPrivate ? "Private" : "Tabs")
                .font(NookDesign.Font.titleLarge)
                .contentTransition(.opacity)
            Spacer(minLength: 0)
            // Into the private tabs and back out; lit while they are the ones showing. Held,
            // it offers to close them.
            SheetCircle(symbol: "eye.slash.fill", label: isPrivate ? "Leave Private Browsing" : "Private Browsing", isOn: isPrivate) {
                withAnimation(BrowserModel.privateMotion) {
                    if model.isPrivate { model.showRegular() } else { model.showPrivate() }
                }
            }
            .contextMenu {
                if model.privateWindow != nil {
                    Button("Close Private Tabs", systemImage: "xmark", role: .destructive) {
                        withAnimation(BrowserModel.privateMotion) { model.closePrivate() }
                    }
                }
            }
            SheetCircle(symbol: "plus", label: isPrivate ? "New Private Tab" : "New Tab") {
                // The bar closes the list as it rises for typing, in one move.
                model.wantsCompose = true
            }
            // Locked private tabs open nothing new until they are unlocked.
            .disabled(locked)
            .opacity(locked ? 0.4 : 1)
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
                withAnimation(BrowserModel.privateMotion) { model.closePrivate() }
            } label: {
                Text("Close Private Tabs")
                    .font(NookDesign.Font.bodyRegular)
                    .foregroundStyle(.secondary)
                    .frame(height: NookDesign.Size.row)
                    .contentShape(Rectangle())
            }
            .buttonStyle(BouncyPress(scale: 0.96))
        }
        .transition(.opacity.combined(with: .scale(scale: 0.94)))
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

    var body: some View {
        if let spaceID = window.spaceID {
            let rows = tabs.rows(space: spaceID)
            List {
                // The space's favorites first, as at the top of the Mac's sidebar: four tiles
                // to a row, over a rule, then the pinned tabs and the tabs. They stay put
                // while the rows below are moved.
                if !tabs.favorites(of: spaceID).isEmpty {
                    FavoritesGrid(spaceID: spaceID) { onSelect() }
                        .padding(.bottom, NookDesign.Spacing.md)
                        .overlay(alignment: .bottom) {
                            if !rows.isEmpty { Divider() }
                        }
                        .listRowInsets(EdgeInsets(
                            top: NookDesign.Spacing.sm, leading: NookDesign.Spacing.rowPadding,
                            bottom: NookDesign.Spacing.sm, trailing: NookDesign.Spacing.rowPadding))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .moveDisabled(true)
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
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            if !row.item.isFolder {
                                // Destructive, so a full swipe slides the row away; grey all the same.
                                Button(role: .destructive) {
                                    tabs.closeAsking(row.item.id)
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
            .contentMargins(.bottom, NookDesign.Spacing.xxxl, for: .scrollContent)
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
                    tabs.select(row.item.id, in: window)
                    onSelect()
                }
        }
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
    }

    /// The same head Settings has: the page's name, large, then where to go and the way out.
    private var header: some View {
        HStack(spacing: NookDesign.Spacing.lg) {
            Text(dotOnly ? "This Page" : "Menu")
                .font(NookDesign.Font.titleLarge)
            Spacer(minLength: 0)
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
            SheetCircle(symbol: "gearshape.fill", label: "Settings", action: onSettings)
            SheetCircle(symbol: "xmark", label: "Close") { model.sheet = nil }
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

    /// What can be done to the page in front: Find, Share and Translate as a row of tiles,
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
                        .toggleStyle(SwitchToggleStyle(tint: NookDesign.Surface.accent))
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
                        .toggleStyle(SwitchToggleStyle(tint: NookDesign.Surface.accent))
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
                    .contentTransition(.numericText(value: zoom))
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
        withAnimation(NookDesign.Motion.press) { zoom = level }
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

    var body: some View {
        VStack(spacing: NookDesign.Spacing.sm) {
            Glyph(symbol, size: 21)
                .foregroundStyle(.secondary)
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
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Glyph(symbol, size: NookDesign.Size.rowGlyph)
                .foregroundStyle(isOn ? AnyShapeStyle(Color.black) : AnyShapeStyle(.secondary))
                .frame(width: NookDesign.Size.row, height: NookDesign.Size.row)
                .background(isOn ? AnyShapeStyle(NookDesign.Surface.film) : AnyShapeStyle(NookDesign.Surface.fillPressed), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(BouncyPress(scale: 0.86))
        .animation(NookDesign.Motion.press, value: isOn)
        .accessibilityLabel(label)
    }
}
