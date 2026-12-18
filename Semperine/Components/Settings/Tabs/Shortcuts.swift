// Licensed under GPL-3.0. See LICENSE.
//
//  Shortcuts.swift
//  Nook
//
//  Created by Maciek Bagiński on 03/08/2025.
//

import SwiftUI
import NookDesign
import NookUI

struct ShortcutsSettingsView: View {
    @State private var searchText = ""
    @Environment(KeyboardShortcutManager.self) var keyboardShortcutManager

    private var shortcutsByCategory: [ShortcutCategory: [KeyboardShortcut]] {
        let matching = keyboardShortcutManager.shortcuts.filter {
            searchText.isEmpty || $0.action.displayName.localizedCaseInsensitiveContains(searchText)
        }
        // Actions whose features Semperine does not have.
        return Dictionary(grouping: matching.filter { !ShortcutAction.retired.contains($0.action) }, by: { $0.action.category })
    }

    var body: some View {
        Form {
            Section {
                Toggle("Detect Website Shortcuts", isOn: Binding(
                    get: { WebsiteShortcutProfile.isFeatureEnabled },
                    set: { WebsiteShortcutProfile.isFeatureEnabled = $0 }
                ))
            } footer: {
                Text("When a website uses the same shortcut, press once for the website, twice for Semperine.")
            }

            // Semperine has one list of tabs, so the space shortcuts have nothing to act on.
            ForEach(ShortcutCategory.allCases.filter { $0 != .spaces }, id: \.self) { category in
                if let categoryShortcuts = shortcutsByCategory[category], !categoryShortcuts.isEmpty {
                    Section(category.displayName) {
                        ForEach(categoryShortcuts, id: \.action) { shortcut in
                            ShortcutRowView(shortcut: shortcut)
                        }
                    }
                }
            }

            Section {
                LabeledContent("Every shortcut as it came") {
                    Button("Reset to Defaults") {
                        keyboardShortcutManager.resetToDefaults()
                    }
                }
            }
        }
        .settingsForm()
        // Pinned above the list, not a card of its own (owner, 2026-12-15: tidy Settings). Not
        // in the title bar: a toolbar there makes this page's title bar taller than the rest.
        .safeAreaInset(edge: .top, spacing: 0) {
            SidebarMenuSearchField(prompt: "Search Shortcuts", text: $searchText)
                .frame(maxWidth: 620)
                .padding(.horizontal, NookDesign.Spacing.xxxl + NookDesign.Spacing.md)
                .padding(.top, NookDesign.Spacing.xl)
                .padding(.bottom, NookDesign.Spacing.sm)
                .frame(maxWidth: .infinity)
                .background(NookDesign.Surface.sheet)
        }
    }
}

// MARK: - Shortcut Row

private struct ShortcutRowView: View {
    let shortcut: KeyboardShortcut
    @Environment(KeyboardShortcutManager.self) var keyboardShortcutManager

    private var keys: KeyCombination? {
        shortcut.isEnabled && !shortcut.keyCombination.key.isEmpty ? shortcut.keyCombination : nil
    }

    var body: some View {
        LabeledContent(shortcut.action.displayName) {
            if shortcut.isCustomizable {
                ShortcutRecorderView(
                    keyCombination: keys,
                    action: shortcut.action,
                    shortcutManager: keyboardShortcutManager,
                    onRecord: { keyboardShortcutManager.updateShortcut(action: shortcut.action, keyCombination: $0) }
                )
            } else {
                Text(keys?.displayString ?? "(none)")
                    .foregroundStyle(.secondary)
            }
        }
    }
}
