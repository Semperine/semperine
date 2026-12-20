// Licensed under GPL-3.0. See LICENSE.
//
//  KeyboardShortcutsSheet.swift
//  Semperine
//
//  A picture of the keyboard with every ⌘ key lit and named, then a legend of the rest
//  (owner, 2026-12-15: "a keyboard shortcuts graphic with a legend of what everything does, for
//  both me and new users"). Help, Keyboard Shortcuts or ⌘/ shows it, and it shows once by itself.
//  Read from the live shortcut table, so keys changed in Settings show as changed.
//

import AppKit
import NookDesign
import NookUI
import SwiftUI

struct KeyboardShortcutsSheet: View {
    let manager: KeyboardShortcutManager?
    let onClose: () -> Void

    static let shownKey = "shortcuts.sheetShown"

    /// Shows the sheet in the front window.
    @MainActor
    static func present(_ browserManager: BrowserManager) {
        UserDefaults.standard.set(true, forKey: shownKey)
        let dialogs = browserManager.dialogManager
        dialogs.showDialog(KeyboardShortcutsSheet(manager: browserManager.keyboardShortcutManager) {
            dialogs.closeDialog()
        })
    }

    /// Once for everyone, new to the app or not, a moment after the first window is up.
    @MainActor
    static func presentOnce(_ browserManager: BrowserManager) {
        guard !UserDefaults.standard.bool(forKey: shownKey) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak browserManager] in
            guard let browserManager, !browserManager.dialogManager.isVisible else { return }
            present(browserManager)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Keyboard Shortcuts")
                        .font(NookDesign.Font.titleLarge)
                    Text("Hold ⌘ and press a lit key. Open this again with ⌘/.")
                        .font(NookDesign.Font.allo(13, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Close", systemImage: "xmark", action: onClose)
                    .labelStyle(.iconOnly)
                    .buttonStyle(SettingsCircleButtonStyle())
                    .keyboardShortcut(.cancelAction)
            }

            KeyboardPicture(labels: commandKeyLabels)
                .frame(maxWidth: .infinity)

            HStack(alignment: .top, spacing: 28) {
                ForEach(legend, id: \.title) { group in
                    LegendColumn(title: group.title, rows: group.rows)
                }
            }
        }
        .padding(28)
        .frame(width: 760)
        .nookFloatingSurface(in: NookDesign.Radius.shape(26))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Keyboard Shortcuts")
    }

    // MARK: - The live table

    private func keys(for action: ShortcutAction) -> String? {
        guard let shortcut = manager?.shortcut(for: action), shortcut.isEnabled,
              !shortcut.keyCombination.key.isEmpty else { return nil }
        return shortcut.keyCombination.displayString
    }

    /// Each key held with ⌘ alone, and the word drawn on it.
    private var commandKeyLabels: [String: String] {
        var labels: [String: String] = ["/": "Shortcuts", ",": "Settings"]
        for shortcut in manager?.shortcuts ?? [] where shortcut.isEnabled
            && shortcut.keyCombination.modifiers == [.command]
            && !ShortcutAction.retired.contains(shortcut.action) {
            var key = KeyCombination.keyName(shortcut.keyCombination.key.lowercased())
            if key == "+" { key = "=" }  // ⌘+ is the = key
            labels[key] = Self.shortLabel(shortcut.action)
        }
        return labels
    }

    private static func shortLabel(_ action: ShortcutAction) -> String {
        switch action {
        case .newTab: "New Tab"
        case .closeTab: "Close"
        case .closeBrowser: "Quit"
        case .togglePinTab: "Bookmark"
        case .undoCloseTab: "Reopen"
        case .focusAddressBar: "Address"
        case .findInPage: "Find"
        case .findNext: "Next"
        case .refresh: "Reload"
        case .toggleSidebar: "Sidebar"
        case .viewHistory: "History"
        case .showBookmarks: "Bookmarks"
        case .newWindow: "Window"
        case .goBack: "Back"
        case .goForward: "Forward"
        case .zoomIn: "Zoom In"
        case .zoomOut: "Zoom Out"
        case .actualSize: "Actual"
        case .printPage: "Print"
        case .stopLoading: "Stop"
        case .goToLastTab: "Last Tab"
        default:
            if let index = [ShortcutAction.goToTab1, .goToTab2, .goToTab3, .goToTab4, .goToTab5, .goToTab6, .goToTab7, .goToTab8].firstIndex(of: action) {
                "Tab \(index + 1)"
            } else {
                action.displayName.split(separator: " ").first.map(String.init) ?? action.displayName
            }
        }
    }

    private struct LegendRow: Hashable {
        let title: String
        let keys: String
    }

    private var legend: [(title: String, rows: [LegendRow])] {
        func rows(_ items: [(ShortcutAction, String?)]) -> [LegendRow] {
            items.compactMap { action, title in
                keys(for: action).map { LegendRow(title: title ?? action.displayName, keys: $0) }
            }
        }
        var tabs = rows([
            (.newTab, nil), (.closeTab, nil), (.undoCloseTab, "Reopen Closed Tab"),
            (.closeOtherTabs, nil), (.togglePinTab, "Bookmark Tab"), (.nextTab, nil), (.previousTab, nil),
        ])
        if let first = keys(for: .goToTab1), let last = keys(for: .goToTab8) {
            tabs.append(LegendRow(title: "Go to Tab 1 to 8", keys: "\(first)–\(last.last.map(String.init) ?? "")"))
        }
        let page = rows([
            (.focusAddressBar, "Edit Address"), (.refresh, "Reload"), (.goBack, "Back"), (.goForward, "Forward"),
            (.findInPage, "Find on Page"), (.toggleTopBarAddressView, nil), (.copyCurrentURL, "Copy Clean Link"),
            (.zoomIn, nil), (.zoomOut, nil),
        ])
        var browser = rows([
            (.showBookmarks, "Bookmarks"), (.bookmarkPage, nil), (.viewHistory, "History"),
            (.viewDownloads, "Downloads Folder"), (.toggleSidebar, "Show or Hide Sidebar"), (.newWindow, nil),
            (.showUra, "Ura, Fonts and Stack"),
        ])
        browser.append(LegendRow(title: "Settings", keys: "⌘,"))
        browser.append(LegendRow(title: "Keyboard Shortcuts", keys: "⌘/"))
        return [("Tabs", tabs), ("This Page", page), ("Browser", browser)]
    }

    // MARK: - Legend

    private struct LegendColumn: View {
        let title: String
        let rows: [LegendRow]

        var body: some View {
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(NookDesign.Font.allo(13, weight: .medium))
                    .foregroundStyle(.secondary)
                ForEach(rows, id: \.self) { row in
                    HStack(spacing: 8) {
                        Text(row.title)
                            .font(NookDesign.Font.allo(13, weight: .medium))
                            .lineLimit(1)
                        Spacer(minLength: 6)
                        KeyChip(text: row.keys)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private struct KeyChip: View {
        let text: String
        @Environment(\.nookPrivateSurfaces) private var isPrivate

        var body: some View {
            Text(text)
                .font(NookDesign.Font.allo(12, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7)
                .frame(minWidth: 26, minHeight: 22)
                .background(NookDesign.Surface.fill(private: isPrivate), in: NookDesign.Radius.shape(6))
        }
    }
}

// MARK: - The keyboard

/// A US keyboard's letter block and the ⌘ key, keys with a ⌘ shortcut in the accent.
private struct KeyboardPicture: View {
    let labels: [String: String]

    private static let rows: [(indent: CGFloat, keys: [String])] = [
        (0, ["`", "1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "-", "="]),
        (24, ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p", "[", "]"]),
        (36, ["a", "s", "d", "f", "g", "h", "j", "k", "l", ";", "'"]),
        (60, ["z", "x", "c", "v", "b", "n", "m", ",", ".", "/"]),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Self.rows.indices, id: \.self) { index in
                let row = Self.rows[index]
                HStack(spacing: 5) {
                    ForEach(row.keys, id: \.self) { key in
                        KeyCap(key: key, label: labels[key])
                    }
                }
                .padding(.leading, row.indent)
            }
            HStack(spacing: 5) {
                KeyCap(key: "⌘", label: "command", width: 74, lit: true)
                KeyCap(key: "", label: nil, width: 260)
                KeyCap(key: "⌘", label: "command", width: 74, lit: true)
            }
            .padding(.leading, 84)
        }
    }
}

private struct KeyCap: View {
    let key: String
    let label: String?
    var width: CGFloat = 44
    var lit: Bool? = nil
    @Environment(\.nookPrivateSurfaces) private var isPrivate

    private var isLit: Bool { lit ?? (label != nil) }

    var body: some View {
        VStack(spacing: 2) {
            Text(key.uppercased())
                .font(NookDesign.Font.allo(14, weight: .semibold))
                .foregroundStyle(isLit ? Color.white : Color.secondary)
            if let label {
                Text(label)
                    .font(NookDesign.Font.allo(8, weight: .semibold))
                    .foregroundStyle(isLit ? Color.white.opacity(0.85) : Color.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 2)
            }
        }
        .frame(width: width, height: 44)
        .background(
            isLit ? AnyShapeStyle(NookDesign.Surface.accent) : AnyShapeStyle(NookDesign.Surface.fill(private: isPrivate)),
            in: NookDesign.Radius.shape(8)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label.map { "Command \(key): \($0)" } ?? key)
        .accessibilityHidden(label == nil)
    }
}
