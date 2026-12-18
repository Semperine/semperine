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

    /// Always neutral: spaces have no colours of their own (owner, 2026-12-12). A colour or
    /// theme in synced data from an older build is ignored.
    public var accentNSColor: PlatformColor {
        PlatformColor.fromHex(Self.neutralAccentHex) ?? .defaultAccent
    }

    public static let neutralAccentHex = "#77777C"
}
