// Licensed under GPL-3.0. See LICENSE.
//
//  SpaceRecord+UI.swift
//  NookWeb
//

import NookTabsCore
import SwiftUI

extension SpaceRecord {
    /// The space's accent color, used for its icon, switcher item and folder icons.
    public var accentColor: Color { Color(platformColor: accentNSColor) }

    /// Neutral until the person picks a color with Edit Theme Color; an imported accent alone
    /// does not tint the window.
    public var accentNSColor: PlatformColor {
        PlatformColor.fromHex(theme == nil ? Self.neutralAccentHex : accentHex) ?? .defaultAccent
    }

    public static let neutralAccentHex = "#77777C"
}
