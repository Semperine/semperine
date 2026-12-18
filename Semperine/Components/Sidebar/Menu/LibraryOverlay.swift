// Licensed under GPL-3.0. See LICENSE.
//
//  LibraryOverlay.swift
//  Nook
//
//  What is left of Arc's library: the window's buttons over the browser. The library itself
//  (History, Archive, Downloads, Devices, pushed in from the side) was removed on 2026-12-13
//  (owner: "I honestly never use any of the stuff in this menu, and it opens behind the main nav
//  sidebar"). History is its own page (⌘Y) and downloads are the sidebar's Downloads popover.
//

import AppKit
import SwiftUI
import NookDesign
import NookTabsCore
import NookWeb
import NookUI

/// The browser, with the window's buttons drawn by the sidebar's state.
struct LibraryPushContainer<Content: View>: View {
    /// Whether the window buttons show at rest (the sidebar, or its hover overlay, is out).
    let lightsVisible: Bool
    @ViewBuilder let content: Content

    init(lightsVisible: Bool, @ViewBuilder content: () -> Content) {
        self.lightsVisible = lightsVisible
        self.content = content()
    }

    var body: some View {
        ZStack {
            TrafficLights(visible: lightsVisible, alpha: 1)
                .frame(width: 0, height: 0)
            content
        }
    }
}

extension EnvironmentValues {
    /// How far the library is out, 0...1. Only `LibraryFade` reads it, so a swipe redraws that alone.
    @Entry var libraryProgress: CGFloat = 0
}

/// The sidebar giving way to the library: fading and drifting toward it, gone once it is out.
struct LibraryFade: ViewModifier {
    @Environment(\.libraryProgress) private var progress

    func body(content: Content) -> some View {
        // Gone by half way. Opacity only: a blur or scale here flattens the AppKit views inside
        // (the space pager tracking the very swipe) into a picture, and the swipe breaks.
        let out = min(progress * 2, 1)
        content
            .opacity(1 - out)
            // Under the library from the first point of the pull, so it never takes its clicks.
            .allowsHitTesting(progress == 0)
    }
}

