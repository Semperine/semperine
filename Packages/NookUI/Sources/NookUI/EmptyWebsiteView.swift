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
        GeometryReader { _ in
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

                // Nothing on the empty page (owner, 2026-12-10: the favorite tiles were dropped;
                // favorites stay at the top of the sidebar).
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
