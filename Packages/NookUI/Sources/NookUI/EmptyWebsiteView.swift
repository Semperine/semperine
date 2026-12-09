// Licensed under GPL-3.0. See LICENSE.
//
//  EmptyWebsiteView.swift
//  Nook
//
//  Created by Maciek Bagiński on 28/07/2025.
//

import SwiftUI
import NookDesign
import NookWeb
import NookTabsCore

public struct EmptyWebsiteView: View {
    @Environment(\.colorScheme) var colorScheme
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(WindowRegistry.self) var windowRegistry
    @Environment(TabsController.self) private var tabs
    @Environment(\.tabActions) private var actions

    public init() {}

    public var body: some View {
        GeometryReader { proxy in
            ZStack {
                // Match the container background so this reads as chrome, not webview content.
                let accent = windowState.isIncognito ? NookDesign.Surface.incognitoAccent : (actions?.accentColor ?? .accentColor)
                let isActive = windowRegistry.activeWindowId == windowState.id

                let theme = windowState.isIncognito ? nil : windowState.spaceDraftTheme ?? windowState.spaceID.flatMap { tabs.space($0)?.theme }
                SpaceChromeBackground(theme: theme, accent: accent, isActive: isActive)
                    #if os(macOS)
                    // A private window's empty page wears the same colour as its chrome.
                    .privateChrome(windowState.isIncognito)
                    #endif
                    .clipShape(NookDesign.Radius.shape(NookDesign.Radius.lg))
                    .nookElevation(.raised)
                    .animation(NookDesign.Motion.standard, value: isActive)

                // The start page: favorites, and nothing else.
                if !windowState.isIncognito, let spaceID = windowState.spaceID {
                    let favorites = tabs.favorites(of: spaceID)
                    if !favorites.isEmpty {
                        StartPageFavorites(items: favorites, width: proxy.size.width)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Favorites as a centered grid of icons with their names, as on Safari's start page.
private struct StartPageFavorites: View {
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(TabsController.self) private var tabs
    let items: [Item]
    let width: CGFloat

    private static let tile: CGFloat = 64
    private static let cell: CGFloat = 96
    private static let gap: CGFloat = 20

    var body: some View {
        let fitting = max(1, Int((width - 2 * Self.gap + Self.gap) / (Self.cell + Self.gap)))
        let columns = min(items.count, min(fitting, 6))
        LazyVGrid(
            columns: Array(repeating: GridItem(.fixed(Self.cell), spacing: Self.gap), count: columns),
            spacing: Self.gap
        ) {
            ForEach(items) { item in
                StartPageTile(
                    title: tabs.title(for: item),
                    icon: tabs.session(for: item.id)?.favicon ?? Image(systemName: "globe"),
                    tile: Self.tile, width: Self.cell
                ) {
                    tabs.select(item.id, in: windowState)
                }
            }
        }
        .padding(Self.gap)
    }
}

private struct StartPageTile: View {
    let title: String
    let icon: Image
    let tile: CGFloat
    let width: CGFloat
    let open: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: open) {
            VStack(spacing: NookDesign.Spacing.md) {
                icon
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: tile / 2, height: tile / 2)
                    .frame(width: tile, height: tile)
                    .background(NookDesign.Radius.shape(NookDesign.Radius.xl).fill(isHovering ? NookDesign.Surface.fillPressed : NookDesign.Surface.fill))
                Text(title)
                    .font(NookDesign.Font.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(width: width)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
        .onHover { hovering in
            withAnimation(NookDesign.Motion.hover(hovering)) { isHovering = hovering }
        }
    }
}
