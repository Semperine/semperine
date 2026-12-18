// Licensed under GPL-3.0. See LICENSE.
//
//  KeyCommands.swift
//  NookiOS
//
//  Shortcuts for a hardware keyboard, Safari's keys where Safari has them (owner,
//  2026-12-08). Holding Command shows them. The buttons draw nothing; they exist only to
//  carry the shortcuts. Locked private tabs answer anything about the page with the list and
//  its Unlock button.
//

import SwiftUI
import NookWeb

struct KeyCommands: View {
    @EnvironmentObject private var model: BrowserModel

    var body: some View {
        // Two groups: a view builder takes at most ten views at one level.
        ZStack {
            Group {
            key("Open Location", "l") { model.radialPick = .search }
            key("New Tab", "t") { model.startNewTab(private: false) }
            key("New Private Tab", "n", [.command, .shift]) { model.startNewTab(private: true) }
            key("Close Tab", "w") {
                page { if let id = model.tabs.selectedItemID(in: model.window) { model.tabs.closeEverywhereAsking(id) } }
            }
            key("Find on Page", "f") {
                page {
                    model.sheet = nil
                    model.isFinding = true
                }
            }
            key("Reload Page", "r") { page { model.selectedSession?.refresh() } }
            key("Back", "[") { page { model.selectedSession?.goBack() } }
            }
            Group {
            key("Forward", "]") { page { model.selectedSession?.goForward() } }
            key("Show Next Tab", .tab, [.control]) { page { model.tabs.selectNext(in: model.window) } }
            key("Show Previous Tab", .tab, [.control, .shift]) { page { model.tabs.selectPrevious(in: model.window) } }
            key("Show Next Tab", "]", [.command, .shift]) { page { model.tabs.selectNext(in: model.window) } }
            key("Show Previous Tab", "[", [.command, .shift]) { page { model.tabs.selectPrevious(in: model.window) } }
            key("Show All Tabs", "\\", [.command, .shift]) { model.showTabList() }
            key("Settings", ",") { model.present(.settings) }
            key("Reopen Closed Tab", "t", [.command, .shift]) { model.tabs.reopenLastClosed(in: model.window) }
            }
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
    }

    private func key(
        _ title: String, _ key: KeyEquivalent, _ modifiers: EventModifiers = .command,
        action: @escaping () -> Void
    ) -> some View {
        Button(title, action: action).keyboardShortcut(key, modifiers: modifiers)
    }

    /// Runs what touches the page in front, unless the private tabs are locked.
    private func page(_ action: () -> Void) {
        if model.isPrivate && model.privateLocked { return model.showTabList() }
        action()
    }
}
