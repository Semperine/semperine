// Licensed under GPL-3.0. See LICENSE.
//
//  SidebarHoverOverlayView.swift
//  Nook
//
//  Created by Jonathan Caudill on 2025-09-13.
//

import SwiftUI
import AppKit
import NookDesign
import NookTabsCore
import NookWeb
import NookUI

struct SidebarHoverOverlayView: View {
    @EnvironmentObject var browserManager: BrowserManager
    @EnvironmentObject var hoverManager: HoverSidebarManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(CommandPalette.self) private var commandPalette
    @Environment(\.nookSettings) var nookSettings

    private let cornerRadius: CGFloat = NookDesign.Radius.lg
    private let horizontalInset: CGFloat = NookDesign.Spacing.md
    private let verticalInset: CGFloat = NookDesign.Spacing.md

    var body: some View {
        overlay
            // The bookmarks panel leaves with the sidebar; ⌘B brings the sidebar out to show it.
            .onChange(of: hoverManager.isOverlayVisible) { _, visible in
                if !visible, !windowState.isSidebarVisible { windowState.isBookmarksVisible = false }
            }
            .onChange(of: windowState.isBookmarksVisible) { _, visible in
                guard visible, !windowState.isSidebarVisible, !hoverManager.isOverlayVisible else { return }
                withAnimation(NookDesign.Motion.quick) { hoverManager.isOverlayVisible = true }
            }
            // A request to type an address shows the sidebar that holds the field.
            .onChange(of: commandPalette.addressRequest?.id) { _, id in
                guard id != nil, !windowState.isSidebarVisible else { return }
                withAnimation(NookDesign.Motion.quick) { hoverManager.isOverlayVisible = true }
            }
    }

    @ViewBuilder
    private var overlay: some View {
        // Only render overlay plumbing when the real sidebar is collapsed
        if !windowState.isSidebarVisible {
            ZStack(alignment: nookSettings.sidebarPosition == .left ? .topLeading : .topTrailing) {
                // Edge hover hotspot
                Color.clear
                    .frame(width: hoverManager.triggerWidth)
                    .contentShape(Rectangle())
                    .onHoverTracking { isIn in
                        if isIn && !windowState.isSidebarVisible {
                            // Smooth but quick, 0.22 s (owner, 2026-12-14: at once felt wrong for the sidebar; "smooth but still quick").
                            withAnimation(NookDesign.Motion.quick) { hoverManager.isOverlayVisible = true }
                        }
                        NSCursor.arrow.set()
                    }

                if hoverManager.isOverlayVisible {
                    SpacesSideBarView()
                        .spaceThemeAppearance(overlayTheme)
                        .frame(width: windowState.sidebarWidth)
                        .environmentObject(browserManager)
                        .environment(windowState)
                        .environment(commandPalette)
                        .environmentObject(browserManager.gradientColorManager)
                        .frame(maxHeight: .infinity)
                        // Clip the floating surface, not descendants: the expanded address
                        // panel is anchored here but deliberately extends over the page.
                        .background {
                            sidebarBackground
                                .nookFloatingSurface(in: NookDesign.Radius.shape(cornerRadius))
                        }
                        .alwaysArrowCursor()
                        .padding(nookSettings.sidebarPosition == .left ? .leading : .trailing, horizontalInset)
                        .padding(.vertical, verticalInset)
                        .transition(
                            .move(edge: nookSettings.sidebarPosition == .left ? .leading : .trailing)
                                .combined(with: .opacity)
                        )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: nookSettings.sidebarPosition == .left ? .topLeading : .topTrailing)
            // Container remains passive; only overlay/hotspot intercept
        }
    }

    private var overlayTheme: SpaceTheme? {
        guard !windowState.isIncognito, let spaceID = windowState.spaceID, spaceID != browserManager.tabs.agentSpaceID else { return nil }
        return browserManager.tabs.space(spaceID)?.theme
    }

    /// The docked sidebar's own background, so the overlay reads as the same sidebar.
    private var sidebarBackground: some View {
        let accent = windowState.isIncognito ? SpaceGradient.incognito.primaryColor : browserManager.gradientColorManager.accentColor
        return SpaceChromeBackground(theme: overlayTheme, accent: accent, isActive: true)
            .spaceThemeAppearance(overlayTheme)
            .privateChrome(windowState.isIncognito)
    }
}
