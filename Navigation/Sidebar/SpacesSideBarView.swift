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
            // The bookmarks panel stands beside this sidebar (`BookmarksOverlay`).
            .anchorPreference(key: BookmarksAnchorKey.self, value: .bounds) {
                windowState.isBookmarksVisible ? $0 : nil
            }
    }

    // MARK: - Main Content

    private var sidebarContent: some View {
        ZStack {
            // The library floats over the window (`LibraryOverlay`), so the sidebar keeps its content.
            if windowState.spaceDraftTheme != nil {
                SpaceCreationSidebar()
                    .padding(.top, nookSettings.sidebarPosition == .left ? NookDesign.Spacing.sidebarTop : NookDesign.Spacing.sidebarInset)
            } else {
                mainSidebarContent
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

            // No media controls here (owner, 2026-12-16: "dont like this, remove it"); macOS's own
            // Now Playing and the media keys control a page's sound. `MediaControlsView` stays, unused.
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

    // MARK: - Context Menu

    private var sidebarContextMenu: some View {
        Group {
            Button {
                commandPalette.open()
            } label: {
                Label("New Tab", systemImage: "plus")
            }

            // What the separator's Clear did: every tab but the window's current one.
            if let spaceID = windowState.spaceID {
                let clearable = tabs.tabsToClear(in: spaceID, keeping: [windowState.selectedItemID].compactMap { $0 })
                Button {
                    clearable.forEach(tabs.remove)
                } label: {
                    Label("Close Other Tabs", systemImage: "xmark")
                }
                .disabled(clearable.isEmpty)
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

    @ViewBuilder
    private func makeSpaceView(for space: SpaceRecord) -> some View {
        VStack(spacing: 0) {
            // No favorites grid (owner, 2026-12-13: "remove the favorites entirely"). Shared with
            // You stays at the top, above the tabs' scroll, while links from other apps are open
            // (owner, 2026-12-17: at the foot "I keep wondering where a link is"); it goes when
            // the last one closes. Bookmarks are the top row's button. None in a private window.
            if !windowState.isIncognito {
                SharedWithYouSection(spaceID: space.id)
                    .padding(.horizontal, NookDesign.Spacing.sidebarInset)
                    .environmentObject(browserManager)
                    .environment(tabs)
                    .environment(\.tabActions, browserManager)
                    .environment(windowState)
                    .environment(windowRegistry)
                    .environment(commandPalette)
                    .environment(\.nookSettings, nookSettings)
            }
            SpaceView(
                spaceID: space.id,
                isActive: windowState.spaceID == space.id,
                isSidebarHovered: $isSidebarHovered
            )
            // Pages are separate hosting views and inherit nothing.
            .environmentObject(browserManager)
            .environment(tabs)
            .environment(\.tabActions, browserManager)
            .environment(windowState)
            .environment(windowRegistry)
            .environment(commandPalette)
            .environment(\.nookSettings, nookSettings)
            .environmentObject(browserManager.gradientColorManager)
            .id(space.id)
            Spacer()
        }
        .modifier(SpaceThemeScope(spaceID: space.id, isIncognito: windowState.isIncognito, base: baseColorScheme))
        .environment(tabs)
    }

    /// Back, forward, reload and New Tab, beside the traffic lights (owner, 2026-12-15; Settings
    /// is the menu and ⌘, only). In full screen there are no traffic lights: the first three sit
    /// at the left and New Tab, a little larger, at the right. The sidebar is shown and hidden from the View
    /// menu, its shortcut, or by hovering the window's edge; it has no button of its own.
    private var titleRow: some View {
        // The history buttons drop out of a sidebar dragged too narrow for them.
        ViewThatFits(in: .horizontal) {
            titleRow(showsHistory: true)
            titleRow(showsHistory: false)
        }
    }

    private func titleRow(showsHistory: Bool) -> some View {
        HStack(spacing: NookDesign.SidebarChrome.gap) {
            if !windowState.isFullScreen { Spacer(minLength: 0) }
            if showsHistory, !nookSettings.topBarAddressView {
                SidebarHistoryButtons()
                    .environmentObject(browserManager)
                    .environment(windowState)
            }
            if windowState.isFullScreen {
                Spacer(minLength: 0)
                bookmarksButton
                Button("New Tab", systemImage: "plus") { commandPalette.open() }
                    .labelStyle(.iconOnly)
                    .font(.system(size: NookDesign.SidebarChrome.icon + 2, weight: .regular))
                    .buttonStyle(NookIconButtonStyle(size: NookDesign.SidebarChrome.button + 6, dimsUntilHover: true))
                    .help("New Tab (⌘T)")
            } else {
                bookmarksButton
                Button("New Tab", systemImage: "plus") { commandPalette.open() }
                    .nookSidebarIconButtons()
                    .help("New Tab (⌘T)")
            }
        }
        .frame(minHeight: NookDesign.SidebarChrome.button)
    }

    /// Bookmarks beside New Tab (owner, 2026-12-17); none in a private window.
    private var bookmarksButton: some View {
        SidebarBookmarksButton()
            .environment(windowState)
            .environment(tabs)
    }

    /// Extensions pinned in Settings. Find, Share, Translate and Bookmarks left the foot
    /// (owner, 2026-12-15): ⌘F, ⇧⌘C, ⌥⌘T, and Bookmarks at the top.
    private var bottomRow: some View {
        HStack(spacing: NookDesign.SidebarChrome.gap) {
            if let extensionManager = browserManager.extensionManager(for: windowState) {
                // The page menu's "…" is in the address field now; pinned extensions stay here.
                Color.clear.frame(width: 0, height: NookDesign.SidebarChrome.button)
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
            // No Downloads button or list (owner, 2026-12-15: "I dont like downloads history at
            // the bottom"); the downloads shortcut opens the Downloads folder. New Tab is in the
            // top row.
        }
        .padding(.horizontal, NookDesign.Spacing.sidebarInset)
    }

    // MARK: - Dialogs

    /// Opens Create a Space in the sidebar, with a random preset previewing in the window.
    private func showSpaceCreationDialog() {
        windowState.spaceDraftTheme = SpaceTheme(points: [.center])
    }


    // MARK: - Computed Properties

    private var menuTransition: AnyTransition {
        .move(edge: nookSettings.sidebarPosition == .left ? .leading : .trailing)
            .combined(with: .opacity)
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

/// Each cached page of the paging host takes the window's appearance.
private struct SpaceThemeScope: ViewModifier {
    @Environment(TabsController.self) private var tabs
    let spaceID: UUID
    let isIncognito: Bool
    let base: ColorScheme?

    func body(content: Content) -> some View {
        // Spaces have no colours of their own (owner, 2026-12-12): every page follows the app.
        content
            .environment(\.nookUsesDefaultSpaceTheme, true)
            .transformEnvironment(\.colorScheme) { scheme in
                if let base { scheme = base }
            }
    }
}
