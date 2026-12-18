// Licensed under GPL-3.0. See LICENSE.
//
//  CommandPalette.swift
//  Nook
//
//  Per-window command palette state and actions
//

import Foundation
import SwiftUI

@MainActor
@Observable
class CommandPalette {
    /// Whether the command palette is visible
    var isVisible: Bool = false

    /// Text to prefill in the command palette
    var prefilledText: String = ""

    /// Whether pressing Return should navigate the current tab (vs creating new tab)
    var shouldNavigateCurrentTab: Bool = false

    /// A request to type in the sidebar's own address field, in place: ⌘L and editing the page's
    /// own address. A new tab (⌘T, New Tab, a new or private window) opens the palette in the
    /// middle of the window instead, as Arc does (owner, 2026-12-13: "I want the standard new
    /// tab experience to be in the center of the screen just like how Arc had it"). Clicking
    /// the address never centres anything (owner, 2026-12-12). `URLBarView` takes it.
    struct AddressRequest: Equatable {
        let id = UUID()
        let prefill: String
        let opensNewTab: Bool
    }
    var addressRequest: AddressRequest?

    /// The palette lists the bookmarks, and typing narrows them (⌘B; owner, 2026-12-15: the
    /// sidebar keeps no Bookmarks list, so they live behind a key).
    var showsBookmarks: Bool = false

    // MARK: - Actions

    /// Open the command palette with optional prefill text
    func open(prefill: String = "", navigateCurrentTab: Bool = false) {
        if navigateCurrentTab {
            addressRequest = AddressRequest(prefill: prefill, opensNewTab: false)
            return
        }
        prefilledText = prefill
        shouldNavigateCurrentTab = false
        showsBookmarks = false
        DispatchQueue.main.async {
            self.isVisible = true
        }
    }

    /// Opens the palette on the bookmarks; again closes it.
    func toggleBookmarks() {
        if isVisible && showsBookmarks { close(); return }
        prefilledText = ""
        shouldNavigateCurrentTab = false
        showsBookmarks = true
        DispatchQueue.main.async {
            self.isVisible = true
        }
    }

    /// Open the command palette with the current tab's URL
    func openWithCurrentURL(_ url: URL) {
        open(prefill: url.absoluteString, navigateCurrentTab: true)
    }

    /// Close the command palette
    func close() {
        isVisible = false
        shouldNavigateCurrentTab = false
        showsBookmarks = false
        prefilledText = ""
    }

    /// Toggle the command palette visibility
    func toggle() {
        if isVisible {
            close()
        } else {
            open()
        }
    }
}
