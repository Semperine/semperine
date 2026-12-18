// Licensed under GPL-3.0. See LICENSE.
//
//  SpaceThemeBackground.swift
//  NookUI
//
//  The window and sidebar fill: the bar colour, the same in every space. Spaces have no colours
//  of their own (owner, 2026-12-12: "lets just make it really good and keep it that way"); a
//  theme in synced data from an older build is ignored.
//

import SwiftUI
#if os(macOS)
import AppKit
#endif
import NookDesign
import NookTabsCore

public struct SpaceChromeBackground: View {
    let theme: SpaceTheme?
    let accent: Color
    let isActive: Bool
    /// Off for small previews: each live behind-window blur is a WindowServer layer of its own.
    var blursBehind = true


    public init(theme: SpaceTheme?, accent: Color, isActive: Bool, blursBehind: Bool = true) {
        self.theme = theme
        self.accent = accent
        self.isActive = isActive
        self.blursBehind = blursBehind
    }

    public var body: some View {
        #if os(macOS)
        // The phone's solid bar colour, light grey or the blue-grey in dark, so both apps share
        // one chrome. Solid, as on the phone.
        NookDesign.Surface.bar
        #else
        NookDesign.Surface.containerGradient(accent: accent, isActive: isActive)
        #endif
    }
}


extension Color {
    init(_ rgb: ThemeRGB) {
        self.init(.sRGB, red: rgb.r, green: rgb.g, blue: rgb.b)
    }
}

extension View {
    /// Space themes once forced their own light or dark appearance here. Spaces have no
    /// colours now, so the chrome always follows the app's appearance.
    public func spaceThemeAppearance(_ theme: SpaceTheme?) -> some View {
        self
    }
}
