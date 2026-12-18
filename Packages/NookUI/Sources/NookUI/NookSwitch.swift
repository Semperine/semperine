// Licensed under GPL-3.0. See LICENSE.
//
//  NookSwitch.swift
//  Nook
//
//  Created by Bain Gurley on 21/09/2026.
//

import SwiftUI
import NookDesign
#if os(iOS)
import UIKit
#endif

/// A switch drawn in SwiftUI.
///
/// On the Mac it shows its on state regardless of window emphasis. AppKit draws `.switch` in a
/// non-key window unemphasized, so a system toggle inside a floating panel reads as grey and off.
/// Panels stay non-key on purpose: a key borderless panel gets a heavier window shadow that cuts
/// a hard edge around its card.
///
/// On the phone it is the system switch's size and shape (a pill knob on a 63 by 28 track),
/// because iOS 26's own switch draws outside any clip: scrolled past the top of the Menu card it
/// stood over the page (seen 2026-12-13).
public struct NookSwitchToggleStyle: ToggleStyle {
    @Environment(\.nookPrivateSurfaces) private var isPrivate
    #if os(iOS)
    private let track = CGSize(width: 63, height: 28)
    private let knob = CGSize(width: 37, height: 24)
    /// The system switch's off track: grey 120, 120, 128, nearly solid in dark mode; in light at
    /// the Mac's strength, since the system's faint 0.16 nearly vanished on a white card.
    private static let offTrack = Color(uiColor: UIColor { traits in
        UIColor(red: 120 / 255, green: 120 / 255, blue: 128 / 255,
                alpha: traits.userInterfaceStyle == .dark ? 0.85 : 0.24)
    })
    #else
    /// The phone's off track at the Mac's size: the ink's faint overlay vanished on a white card in
    /// light mode, so light uses the system grey at a visible strength.
    private static let offTrack = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.91, green: 0.94, blue: 1.0, alpha: 0.14)
            : NSColor(srgbRed: 120 / 255, green: 120 / 255, blue: 128 / 255, alpha: 0.24)
    })
    private let track = CGSize(width: 38, height: 22)
    private let knob = CGSize(width: 18, height: 18)
    #endif

    private let onColor: Color

    public init(tint: Color = .accentColor) {
        onColor = tint
    }

    public func makeBody(configuration: Configuration) -> some View {
        Capsule()
            .fill(configuration.isOn ? onColor : offColor)
            .frame(width: track.width, height: track.height)
            .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                Capsule()
                    .fill(.white)
                    .frame(width: knob.width, height: knob.height)
                    .shadow(color: .black.opacity(0.18), radius: 1, y: 0.5)
                    .padding(2)
            }
            // The one motion kept short rather than cut (owner, 2026-12-14: "switches can stay
            // with quick motion. Make it .1s").
            .animation(.easeOut(duration: 0.1), value: configuration.isOn)
            .contentShape(Rectangle())
            .onTapGesture { configuration.isOn.toggle() }
            .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }

    private var offColor: Color {
        #if os(iOS)
        Self.offTrack
        #else
        isPrivate ? NookDesign.Surface.privatePlate : Self.offTrack
        #endif
    }
}
