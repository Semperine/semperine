// Licensed under GPL-3.0. See LICENSE.
//
//  SettingsUtils.swift
//  Nook
//
//  Created by Maciek Bagiński on 03/08/2025.
//
import Foundation
import SwiftUI

enum SettingsTabs: String, Hashable, CaseIterable {
    case general
    case appearance
    case privacy
    case adBlocker
    case shortcuts
    case extensions

    var name: String {
        switch self {
        case .general: return "General"
        case .appearance: return "Appearance"
        case .privacy: return "Privacy"
        case .adBlocker: return "Ad Blocker"
        case .shortcuts: return "Shortcuts"
        case .extensions: return "Extensions"
        }
    }

    var icon: String {
        switch self {
        case .general: return "gearshape"
        case .appearance: return "paintbrush"
        case .privacy: return "lock.shield"
        case .adBlocker: return "shield.lefthalf.filled"
        case .shortcuts: return "keyboard"
        case .extensions: return "puzzlepiece.extension"
        }
    }

    /// Extra search terms, so a pane is findable by what it holds rather than only its name.
    var searchKeywords: [String] {
        switch self {
        case .general: return ["startup", "search engine", "tabs", "quit", "update"]
        case .appearance: return ["theme", "dark", "light", "sidebar"]
        case .privacy: return ["cookies", "cache", "tracking", "website data"]
        case .adBlocker: return ["ads", "filters", "blocking", "allowlist", "whitelist"]
        case .shortcuts: return ["keyboard", "keys", "hotkeys"]
        case .extensions: return ["web extensions", "chrome", "add-ons"]
        }
    }

    func matches(_ query: String) -> Bool {
        let term = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !term.isEmpty else { return true }
        return name.lowercased().contains(term)
            || searchKeywords.contains { $0.contains(term) }
    }

    /// One quiet gray for every tab, as in System Settings' own monochrome rows.
    var iconColor: Color { .gray }

    /// Sidebar groups, separated by visual spacing. A titled group gets a section header.
    static var sidebarGroups: [(title: String?, tabs: [SettingsTabs])] {
        [
            (nil, [.general, .appearance]),
            (nil, [.privacy, .adBlocker]),
            (nil, [.shortcuts, .extensions]),
        ]
    }
}
