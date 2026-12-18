// Licensed under GPL-3.0. See LICENSE.
//
//  PrivateChrome.swift
//  NookUI
//
//  The colour of a Mac private window's chrome: `Surface.privateWindow`, near black with the
//  slightest blue, solid, in either appearance (owner, 2026-12-12: "make private windows match
//  too, not pure black", then the phone's navy was far too blue: "basically black on private
//  with the slightest blue tint").
//

#if os(macOS)
import SwiftUI
import NookDesign

struct PrivateChromeOverlay: ViewModifier {
    let isPrivate: Bool

    func body(content: Content) -> some View {
        content
            .overlay(isPrivate ? NookDesign.Surface.privateWindow : Color.clear)
    }
}

public extension View {
    /// Lays the private colour over a private window's chrome; nothing over a regular one.
    func privateChrome(_ isPrivate: Bool) -> some View {
        modifier(PrivateChromeOverlay(isPrivate: isPrivate))
    }
}
#endif
