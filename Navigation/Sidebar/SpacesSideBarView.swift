// Licensed under GPL-3.0. See LICENSE.
//
//  SpacesSideBarView.swift
//  Nook
//
//  Created by Maciek Bagiński on 30/07/2025.
//  Refactored by Aether on 15/11/2025.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers
import NookDesign
import NookSettings
import NookSync
import NookTabsCore
import NookWeb
import NookUI

struct SpacesSideBarView: View {
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(TabsController.self) private var tabs
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.nookBaseColorScheme) private var baseColorScheme
    @Environment(WindowRegistry.self) private var windowRegistry
    @Environment(\.nookSettings) var nookSettings
    @Environment(CommandPalette.self) var commandPalette

    // Hover states
    @State private var isSidebarHovered: Bool = false
    @State private var isMenuButtonHovered = false
    @State private var isDownloadsHovered = false
    @State private var showDownloadsMenu = false
    @State private var animateDownloadsMenu: Bool = false
    @State private var showThemeEditor = false

    var body: some View {
        sidebarContent
            .contentShape(Rectangle())
            .onHoverTracking { state in
                guard state != isSidebarHovered else { return }
                isSidebarHovered = state
                windowState.sidebarHoverCount += state ? 1 : -1
            }
            .onDisappear {
                guard isSidebarHovered else { return }
                isSidebarHovered = false
                windowState.sidebarHoverCount -= 1
            }
            .contextMenu {
                sidebarContextMenu
            }
            // Beside the sidebar, low down, so the panel covers the page rather than the tabs.
            .popover(
                isPresented: $showThemeEditor,
                attachmentAnchor: .point(UnitPoint(x: nookSettings.sidebarPosition == .left ? 1 : 0, y: 0.7)),
                arrowEdge: nookSettings.sidebarPosition == .left ? .trailing : .leading
            ) {
                if let space = themeableSpace {
                    SpaceThemeEditor(space: space)
                        .environment(tabs)
                }
            }
    }

    /// The window's space when it can take a theme: not a private window, not the Agent space.
    private var themeableSpace: SpaceRecord? {
        guard !windowState.isIncognito, let spaceID = windowState.spaceID,
              let space = tabs.space(spaceID), !space.isAgent else { return nil }
        return space
    }

    // MARK: - Main Content

    private var sidebarContent: some View {
        ZStack {
            // The library floats over the window (`LibraryOverlay`), so the sidebar keeps its content.
            if windowState.spaceDraftTheme != nil {
                SpaceCreationSidebar()
                    .padding(.top, nookSettings.sidebarPosition == .left ? NookDesign.Spacing.sidebarTop : NookDesign.Spacing.sidebarInset)
                    .transition(.opacity)
            } else {
                mainSidebarContent
                    .transition(.opacity)
            }
        }
    }

    @ObservedObject private var dragSession = NookDragSessionManager.shared

    private var mainSidebarContent: some View {
        return VStack(spacing: NookDesign.Spacing.sectionGap) {
            // History buttons: share the traffic-light row on the left, their own row on the right.
            if nookSettings.sidebarPosition != .left {
                titleRow
                    .padding(.horizontal, NookDesign.Spacing.sidebarInset)
            }

            // Header (URL bar and its anchored suggestions)
            SidebarHeader(isSidebarHovered: isSidebarHovered)
                .environmentObject(browserManager)
                .environment(windowState)
                .zIndex(10)

            // Spaces page view with draggable spacer
            ZStack {
                spacesPageView
                    .zIndex(1)

                // Bottom spacer for window dragging
                Color.clear
                    .contentShape(Rectangle())
                    .conditionalWindowDrag()
                    .frame(minHeight: NookDesign.Size.bottomBar)
                    .zIndex(0)
            }

            // Downloads menu hover overlay
            if showDownloadsMenu, !browserManager.downloadManager.recentDownloads.isEmpty {
                downloadsMenuOverlay
            }

            // Video left playing in another tab, directly above the media controls
            SidebarPiPView()
                .environmentObject(browserManager)
                .environment(windowState)

            // Media controls. Hides itself while the video is showing above it.
            MediaControlsView()
                .environmentObject(browserManager)
                .environment(windowState)

            bottomRow
        }
        // Extra top padding when sidebar is on the left to avoid overlapping native traffic light buttons
        .padding(.top, nookSettings.sidebarPosition == .left ? NookDesign.Spacing.sidebarTop : NookDesign.Spacing.sidebarInset)
        .overlay(alignment: .topLeading) {
            if nookSettings.sidebarPosition == .left {
                titleRow
                    .frame(height: NookDesign.Spacing.sidebarTop)
                    // Full screen has no window buttons here, so the row starts at the edge.
                    .padding(.leading, windowState.isFullScreen ? NookDesign.Spacing.sidebarInset : NookDesign.SidebarChrome.trafficLightsInset)
                    .padding(.trailing, NookDesign.Spacing.sidebarInset)
            }
        }
        .padding(.bottom, NookDesign.Spacing.sidebarInset)
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear {
                        updateSidebarScreenFrame(geo)
                    }
                    .onChange(of: geo.frame(in: .global)) { _, _ in
                        updateSidebarScreenFrame(geo)
                    }
            }
        )
    }

    private func updateSidebarScreenFrame(_ geo: GeometryProxy) {
        let frame = geo.frame(in: .global)
        guard let window = windowState.window ?? NSApp.windows.first(where: { $0.isVisible }),
              let contentView = window.contentView else { return }
        let appKitY = contentView.bounds.height - frame.maxY
        let bottomLeft = NSPoint(x: frame.origin.x, y: appKitY)
        let screenBottomLeft = window.convertPoint(toScreen: bottomLeft)
        dragSession.sidebarScreenFrame = CGRect(
            x: screenBottomLeft.x,
            y: screenBottomLeft.y,
            width: frame.width,
            height: frame.height
        )
    }

    // MARK: - Spaces Page View

    private var spacesPageView: some View {
        // Semperine shows one list of tabs. The model still has spaces underneath (an import from
        // Arc or Nook can bring several), so the window keeps to the one it is on.
        let all = tabs.switchableSpaces(for: windowState)
        let spaces = Array((all.filter { $0.id == windowState.spaceID } + all).prefix(1))

        return Group {
            if spaces.isEmpty {
                emptyStateView
            } else {
                spacesContent(spaces: spaces)
            }
        }
    }

    private func spacesContent(spaces: [SpaceRecord]) -> some View {
        // A deleted (or private-window) space falls back to the first one still here.
        let selection = Binding<UUID> {
            spaces.first { $0.id == windowState.spaceID }?.id ?? spaces[0].id
        } set: { newID in
            tabs.setSpace(newID, in: windowState)
        }

        return PageView(selection: selection) {
            ForEach(spaces) { space in
                makeSpaceView(for: space)
            }
        }
        .pageViewStyle(.scroll)
        .pageSwipeEnabled(false)
        .contentShape(Rectangle())
        // Pages are cached hosting views; a different set of spaces needs new pages.
        .id(spaces.map(\.id))
        .onAppear {
            if !spaces.contains(where: { $0.id == windowState.spaceID }) {
                tabs.setSpace(spaces[0].id, in: windowState)
            }
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: NookDesign.Spacing.xl) {
            Image(systemName: "square.grid.2x2")
                .font(NookDesign.Font.hero)
                .foregroundColor(.secondary)
            VStack(spacing: NookDesign.Spacing.md) {
                Text("No Tabs")
                    .font(.title2)
                    .fontWeight(.semibold)
                Text("Open a new tab to start browsing")
                    .font(.body)
                    .foregroundColor(.secondary)
            }
            Button(action: showSpaceCreationDialog) {
                Label("Create Space", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
    }

    // MARK: - Downloads Menu

    private var downloadsMenuOverlay: some View {
        SidebarMenuHoverDownloads(isVisible: animateDownloadsMenu)
            .onHoverTracking { isDownloadsHovered = $0 }
    }

    // MARK: - Context Menu

    private var sidebarContextMenu: some View {
        Group {
            Button {
                commandPalette.open()
            } label: {
                Label("New Tab", systemImage: "plus")
            }

            Button {
                if let spaceID = windowState.spaceID {
                    tabs.createFolderForRename(in: .tabs(spaceID: spaceID), after: nil)
                }
            } label: {
                Label("New Folder", systemImage: "folder.badge.plus")
            }

            if themeableSpace != nil {
                Divider()

                Button {
                    showThemeEditor = true
                } label: {
                    Label("Edit Theme Color…", systemImage: "paintpalette")
                }
            }

            Divider()

            Menu {
                ForEach(SidebarPosition.allCases) { position in
                    Toggle(isOn: Binding(
                        get: { nookSettings.sidebarPosition == position },
                        set: { _ in nookSettings.sidebarPosition = position }
                    )) {
                        Label(position.displayName, systemImage: position.icon)
                    }
                }
            } label: {
                Label("Position", systemImage: nookSettings.sidebarPosition.icon)
            }
        }
    }

    // MARK: - Helper Functions

    private func handleMenuTap() {
        LibraryMotion.present(windowState)
    }

    private func handleMenuHover(_ isHovered: Bool) {
        if isHovered {
            showDownloadsMenu = true
            animateDownloadsMenu = true
        } else {
            hideMenuAfterDelay()
        }
    }

    private func hideMenuAfterDelay() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            if !isMenuButtonHovered, !isDownloadsHovered {
                animateDownloadsMenu = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    showDownloadsMenu = false
                }
            }
        }
    }

    @ViewBuilder
    private func makeSpaceView(for space: SpaceRecord) -> some View {
        VStack(spacing: 0) {
            if !windowState.isIncognito {
                ResizableSpaceFavorites(spaceID: space.id)
                .environmentObject(browserManager)
                .environment(tabs)
                .environment(windowState)
                .environment(windowRegistry)
                .environment(\.nookSettings, nookSettings)
                .padding(.horizontal, NookDesign.Spacing.sidebarInset)
                .padding(.bottom, NookDesign.Spacing.sectionGap)
            }

            SpaceView(
                spaceID: space.id,
                isActive: windowState.spaceID == space.id,
                isSidebarHovered: $isSidebarHovered
            )
            // Pages are separate hosting views and inherit nothing; a split row needs `tabs`.
            .environmentObject(browserManager)
            .environment(tabs)
            .environment(\.tabActions, browserManager)
            .environment(windowState)
            .environment(windowRegistry)
            .environment(commandPalette)
            .environment(\.nookSettings, nookSettings)
            .environmentObject(browserManager.gradientColorManager)
            .environmentObject(browserManager.splitManager)
            .id(space.id)
            Spacer()
        }
        .modifier(SpaceThemeScope(spaceID: space.id, isIncognito: windowState.isIncognito, base: baseColorScheme))
        .environment(tabs)
    }

    /// Back, forward and reload at the trailing edge, beside the traffic lights. The sidebar is
    /// shown and hidden from the View menu, its shortcut, or by hovering the window's edge; it
    /// has no button of its own.
    private var titleRow: some View {
        // The history buttons drop out of a sidebar dragged too narrow for them.
        ViewThatFits(in: .horizontal) {
            titleRow(showsHistory: true)
            titleRow(showsHistory: false)
        }
    }

    private func titleRow(showsHistory: Bool) -> some View {
        // No sidebar button: View, Toggle Sidebar (Command-S) and the window's edge show and
        // hide it (owner, 2026-12-08). The row keeps a button's height when the history drops out.
        HStack(spacing: NookDesign.SidebarChrome.gap) {
            Spacer(minLength: 0)
            if showsHistory, !nookSettings.topBarAddressView {
                SidebarHistoryButtons()
                    .environmentObject(browserManager)
                    .environment(windowState)
            }
        }
        .frame(minHeight: NookDesign.SidebarChrome.button)
    }

    /// Page controls along the bottom edge: translate, site controls, pinned extensions and
    /// downloads. The top row keeps only the sidebar button and history, and the address bar
    /// holds the address and nothing else.
    private var bottomRow: some View {
        HStack(spacing: NookDesign.SidebarChrome.gap) {
            if let session = browserManager.tabs.selectedSession(in: windowState), session.canTranslate {
                Button(session.isTranslated ? "Show Original" : "Translate Page", systemImage: "globe") {
                    session.toggleTranslation()
                }
                .nookSidebarIconButtons()
                // A thin ring closes around the globe while the page is being translated.
                .overlay {
                    if let progress = session.translationProgress {
                        Circle()
                            .trim(from: 0, to: max(0.03, progress))
                            .stroke(.primary, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .frame(width: 23, height: 23)
                            .allowsHitTesting(false)
                            .transition(.opacity)
                            .animation(NookDesign.Motion.quick, value: progress)
                    }
                }
                .animation(NookDesign.Motion.quick, value: session.translationProgress == nil)
                .help(session.isTranslated ? "Show Original" : "Translate Page")
            }
            if let extensionManager = browserManager.extensionManager(for: windowState) {
                ExtensionLibraryButton()
                    .environmentObject(browserManager)
                    .onAppear {
                        let installedIDs = extensionManager.installedExtensions.filter { $0.isEnabled }.map { $0.id }
                        browserManager.nookSettings?.migrateExtensionPinStateIfNeeded(installedExtensionIDs: installedIDs)
                    }
                let pinnedIDs = browserManager.nookSettings?.pinnedExtensionIDs ?? []
                let pinnedExtensions = extensionManager.installedExtensions.filter { pinnedIDs.contains($0.id) }
                if !pinnedExtensions.isEmpty {
                    ExtensionActionView(extensions: pinnedExtensions)
                        .environmentObject(browserManager)
                }
            }
            // Downloads, Safari's way: the button is here only while there is something to show.
            if !browserManager.downloadManager.recentDownloads.isEmpty {
                Button("Downloads", systemImage: "arrow.down.circle") {
                    let show = !showDownloadsMenu
                    showDownloadsMenu = show
                    animateDownloadsMenu = show
                }
                .symbolEffect(.bounce, value: browserManager.downloadManager.completedCount)
                .nookSidebarIconButtons()
                .anchorPreference(key: DownloadsButtonAnchorKey.self, value: .bounds) { $0 }
                .help("Downloads")
            }
            // Other devices, the same way: here only while another device has tabs open.
            if !windowState.isIncognito, let engine = browserManager.tabs.syncEngine,
               engine.otherDevices.contains(where: { !$0.tabs.isEmpty }) {
                Button("Tabs on Other Devices", systemImage: "laptopcomputer.and.iphone") {
                    windowState.sidebarMenuSelectedTab = .devices
                    LibraryMotion.present(windowState)
                }
                .nookSidebarIconButtons()
                .help("Tabs on Other Devices")
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, NookDesign.Spacing.sidebarInset)
    }

    // MARK: - Dialogs

    /// Opens Create a Space in the sidebar, with a random preset previewing in the window.
    private func showSpaceCreationDialog() {
        withAnimation(NookDesign.Motion.standard) {
            windowState.isSidebarMenuVisible = false
            windowState.spaceDraftTheme = .randomPreset()
        }
    }


    // MARK: - Computed Properties

    private var menuTransition: AnyTransition {
        .move(edge: nookSettings.sidebarPosition == .left ? .leading : .trailing)
            .combined(with: .opacity)
    }
}

/// Observe width inside the cached page rather than rebuilding the paging controller.
private struct ResizableSpaceFavorites: View {
    @Environment(BrowserWindowState.self) private var windowState
    let spaceID: UUID

    var body: some View {
        PinnedGrid(width: windowState.sidebarContentWidth, spaceID: spaceID)
    }
}

/// The color scheme the window had before the current space's theme forced one on its chrome.
private struct BaseColorSchemeKey: EnvironmentKey { static let defaultValue: ColorScheme? = nil }

extension EnvironmentValues {
    var nookBaseColorScheme: ColorScheme? {
        get { self[BaseColorSchemeKey.self] }
        set { self[BaseColorSchemeKey.self] = newValue }
    }
}

/// The paging host caches its content; observe theme edits inside each cached page. Each page
/// takes its own space's forced scheme, so a neighbour mid-swipe is not drawn in the current one's.
private struct SpaceThemeScope: ViewModifier {
    @Environment(TabsController.self) private var tabs
    let spaceID: UUID
    let isIncognito: Bool
    let base: ColorScheme?

    func body(content: Content) -> some View {
        let space = tabs.space(spaceID)
        let theme = isIncognito || space?.isAgent == true ? nil : space?.theme
        content
            .environment(\.nookUsesDefaultSpaceTheme, space?.theme == nil)
            .transformEnvironment(\.colorScheme) { scheme in
                switch theme?.mode {
                case .light?: scheme = .light
                case .dark?: scheme = .dark
                case .auto?, nil: if let base { scheme = base }
                }
            }
    }
}
