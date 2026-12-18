// Licensed under GPL-3.0. See LICENSE.
//
//  ExtensionLibraryButton.swift
//  Nook
//

import SwiftUI
import NookDesign
import NookWeb
import NookUI

/// The page menu's "…". It sits at the end of the address field, as the phone's does in its
/// bar (owner, 2026-12-13: "put the three dots this page menu back in the address bar").
struct ExtensionLibraryButton: View {
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState

    var body: some View {
        // The panel grows out of it on the overlay's own animation.
        Button("This Page", systemImage: "ellipsis") {
            windowState.isExtensionLibraryVisible.toggle()
        }
        .labelStyle(.iconOnly)
        .font(.system(size: NookDesign.Size.rowGlyph, weight: .semibold))
        .buttonStyle(NookIconButtonStyle(size: NookDesign.Size.chromeControl - 8, dimsUntilHover: true))
        .help("This Page")
        // The overlay in WindowView hangs off this frame.
        .anchorPreference(key: ExtensionLibraryAnchorKey.self, value: .bounds) { $0 }
    }
}
