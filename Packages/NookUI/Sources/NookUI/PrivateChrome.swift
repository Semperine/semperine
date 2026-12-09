// Licensed under GPL-3.0. See LICENSE.
//
//  PrivateChrome.swift
//  NookUI
//
//  The colour laid over a Mac private window's chrome: pure black while the app is dark, and
//  the private navy (`Surface.privateTint`) while it is light (owner, 2026-12-08: the navy on
//  the dark appearance read as barely different from it). A private window is always dark
//  itself, so the app's appearance decides, not the window's: the system's, or the one chosen
//  in Settings, which sets the app's.
//

#if os(macOS)
import AppKit
import SwiftUI
import NookDesign

struct PrivateChromeOverlay: ViewModifier {
    let isPrivate: Bool

    @State private var appIsDark = true

    func body(content: Content) -> some View {
        content
            .overlay(isPrivate ? (appIsDark ? Color.black : NookDesign.Surface.privateTint) : Color.clear)
            // Sends the current appearance at once, then each change of it.
            .onReceive(NSApp.publisher(for: \.effectiveAppearance)) { appearance in
                appIsDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            }
    }
}

public extension View {
    /// Lays the private colour over a private window's chrome; nothing over a regular one.
    func privateChrome(_ isPrivate: Bool) -> some View {
        modifier(PrivateChromeOverlay(isPrivate: isPrivate))
    }
}
#endif
