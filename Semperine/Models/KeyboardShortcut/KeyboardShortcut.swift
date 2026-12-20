// Licensed under GPL-3.0. See LICENSE.
//
//  KeyboardShortcut.swift
//  Nook
//
//  Created by Jonathan Caudill on 09/30/2025.
//

import Foundation
import AppKit

// MARK: - Keyboard Shortcut Data Model
struct KeyboardShortcut: Identifiable, Hashable, Codable {
    let id: UUID
    let action: ShortcutAction
    var keyCombination: KeyCombination
    var isEnabled: Bool = true
    var isCustomizable: Bool = true

    init(action: ShortcutAction, keyCombination: KeyCombination, isEnabled: Bool = true, isCustomizable: Bool = true) {
        self.id = UUID()
        self.action = action
        self.keyCombination = keyCombination
        self.isEnabled = isEnabled
        self.isCustomizable = isCustomizable
    }

    /// Unique hash for O(1) lookup: "cmd+shift+t". A cleared shortcut gets its own key per action.
    var lookupKey: String {
        keyCombination.key.isEmpty ? "none:\(action.rawValue)" : keyCombination.lookupKey
    }

    /// An action with no keys by default. It shows in Settings, where a person can give it some.
    static func unbound(_ action: ShortcutAction) -> KeyboardShortcut {
        KeyboardShortcut(action: action, keyCombination: KeyCombination(key: ""), isEnabled: false)
    }
}

// MARK: - Shortcut Actions
enum ShortcutAction: String, CaseIterable, Hashable, Codable {
    // Navigation
    case goBack = "go_back"
    case goForward = "go_forward"
    case refresh = "refresh"
    case clearCookiesAndRefresh = "clear_cookies_and_refresh"

    // Tab Management
    case newTab = "new_tab"
    case closeTab = "close_tab"
    case undoCloseTab = "undo_close_tab"
    case closeOtherTabs = "close_other_tabs"           // Cmd+Option+W, Safari's
    case nextTab = "next_tab"
    case previousTab = "previous_tab"
    case goToTab1 = "go_to_tab_1"
    case goToTab2 = "go_to_tab_2"
    case goToTab3 = "go_to_tab_3"
    case goToTab4 = "go_to_tab_4"
    case goToTab5 = "go_to_tab_5"
    case goToTab6 = "go_to_tab_6"
    case goToTab7 = "go_to_tab_7"
    case goToTab8 = "go_to_tab_8"
    case goToLastTab = "go_to_last_tab"
    case duplicateTab = "duplicate_tab"
    case toggleTopBarAddressView = "toggle_top_bar_address_view"

    // Space Management
    case nextSpace = "next_space"
    case previousSpace = "previous_space"
    case goToSpace1 = "go_to_space_1"
    case goToSpace2 = "go_to_space_2"
    case goToSpace3 = "go_to_space_3"
    case goToSpace4 = "go_to_space_4"
    case goToSpace5 = "go_to_space_5"
    case goToSpace6 = "go_to_space_6"
    case goToSpace7 = "go_to_space_7"
    case goToSpace8 = "go_to_space_8"
    case goToSpace9 = "go_to_space_9"

    // Window Management
    case newWindow = "new_window"
    case closeWindow = "close_window"
    case closeBrowser = "close_browser"
    case toggleFullScreen = "toggle_full_screen"

    // Tools & Features
    case openCommandPalette = "open_command_palette"
    case openDevTools = "open_dev_tools"
    case showUra = "show_ura"                          // Cmd+Shift+U, Ura built in
    case openDevPanel = "open_dev_panel"
    case pickElement = "pick_element"
    case viewDownloads = "view_downloads"
    case viewHistory = "view_history"
    case bookmarkPage = "bookmark_page"
    case showBookmarks = "show_bookmarks"
    case expandAllFolders = "expand_all_folders"

    // Missing actions that exist in NookCommands but not here
    case focusAddressBar = "focus_address_bar"  // Cmd+L
    case findInPage = "find_in_page"            // Cmd+F
    case zoomIn = "zoom_in"                     // Cmd++
    case zoomOut = "zoom_out"                   // Cmd+-
    case actualSize = "actual_size"             // Cmd+0

    // NEW: Menu items in NookCommands that were missing ShortcutAction definitions
    case toggleSidebar = "toggle_sidebar"                      // Cmd+S
    case toggleAIAssistant = "toggle_ai_assistant"             // retired
    case togglePictureInPicture = "toggle_pip"                 // Cmd+Shift+P
    case copyCurrentURL = "copy_current_url"                   // Cmd+Shift+C
    case printPage = "print_page"                              // Cmd+P
    case hardReload = "hard_reload"                            // Cmd+Shift+R
    case muteUnmuteAudio = "mute_unmute_audio"                 // Ctrl+M
    case installExtension = "install_extension"                // no default
    case customizeSpaceGradient = "customize_space_gradient"   // Cmd+Option+G
    case organizeTabs = "organize_tabs"                        // retired
    case togglePinTab = "toggle_pin_tab"                       // Cmd+D
    case stopLoading = "stop_loading"                          // Cmd+.
    case findNext = "find_next"                                // Cmd+G
    case findPrevious = "find_previous"                        // Cmd+Shift+G
    case toggleExtensionLibrary = "toggle_extension_library"   // Cmd+Shift+E

    /// Actions with nothing left to act on: Semperine has no AI features and one list of tabs.
    /// The cases stay so a saved shortcut table that names them still decodes. They get no
    /// default keys and are dropped from a saved table, so their old keys pass through.
    static let retired: Set<ShortcutAction> = [
        .toggleAIAssistant, .organizeTabs, .nextSpace, .previousSpace,
        .goToSpace1, .goToSpace2, .goToSpace3, .goToSpace4, .goToSpace5,
        .goToSpace6, .goToSpace7, .goToSpace8, .goToSpace9,
        // Cut 2026-12-13 (owner: the extras go): Nook's leftovers, and Pin with the Mac's pinning.
        // Pin came back with the pinned section (owner, 2026-12-15).
        .clearCookiesAndRefresh, .duplicateTab, .pickElement, .openDevPanel,
        // This Page went (owner, 2026-12-15); its tools are at the sidebar's foot.
        .toggleExtensionLibrary,
    ]

    var displayName: String {
        switch self {
        case .goBack: return "Go Back"
        case .goForward: return "Go Forward"
        case .refresh: return "Refresh"
        case .clearCookiesAndRefresh: return "Clear Cookies and Refresh"
        case .newTab: return "New Tab"
        case .closeTab: return "Close Tab"
        case .undoCloseTab: return "Undo Close Tab"
        case .closeOtherTabs: return "Close Other Tabs"
        case .nextTab: return "Next Tab"
        case .previousTab: return "Previous Tab"
        case .goToTab1: return "Go to Tab 1"
        case .goToTab2: return "Go to Tab 2"
        case .goToTab3: return "Go to Tab 3"
        case .goToTab4: return "Go to Tab 4"
        case .goToTab5: return "Go to Tab 5"
        case .goToTab6: return "Go to Tab 6"
        case .goToTab7: return "Go to Tab 7"
        case .goToTab8: return "Go to Tab 8"
        case .goToLastTab: return "Go to Last Tab"
        case .duplicateTab: return "Duplicate Tab"
        case .toggleTopBarAddressView: return "Translate Page"
        case .nextSpace: return "Next Space"
        case .previousSpace: return "Previous Space"
        case .goToSpace1: return "Go to Space 1"
        case .goToSpace2: return "Go to Space 2"
        case .goToSpace3: return "Go to Space 3"
        case .goToSpace4: return "Go to Space 4"
        case .goToSpace5: return "Go to Space 5"
        case .goToSpace6: return "Go to Space 6"
        case .goToSpace7: return "Go to Space 7"
        case .goToSpace8: return "Go to Space 8"
        case .goToSpace9: return "Go to Space 9"
        case .newWindow: return "New Window"
        case .closeWindow: return "Close Window"
        case .closeBrowser: return "Close Browser"
        case .toggleFullScreen: return "Toggle Full Screen"
        case .openCommandPalette: return "Open Command Palette"
        case .openDevTools: return "Developer Tools"
        case .showUra: return "Ura"
        case .openDevPanel: return "Developer Panel"
        case .pickElement: return "Pick Element"
        case .viewDownloads: return "View Downloads"
        case .viewHistory: return "View History"
        case .bookmarkPage: return "Bookmark This Page"
        case .showBookmarks: return "Show Bookmarks"
        case .expandAllFolders: return "Expand All Folders"
        case .focusAddressBar: return "Focus Address Bar"
        case .findInPage: return "Find in Page"
        case .zoomIn: return "Zoom In"
        case .zoomOut: return "Zoom Out"
        case .actualSize: return "Actual Size"
        case .toggleSidebar: return "Toggle Sidebar"
        case .toggleAIAssistant: return "Toggle AI Assistant"
        case .togglePictureInPicture: return "Toggle Picture in Picture"
        case .copyCurrentURL: return "Copy Current URL"
        case .printPage: return "Print"
        case .hardReload: return "Hard Reload"
        case .muteUnmuteAudio: return "Mute/Unmute Audio"
        case .installExtension: return "Install Extension"
        case .customizeSpaceGradient: return "Sidebar Color"
        case .organizeTabs: return "Organize Tabs"
        case .togglePinTab: return "Add to or Remove from Bookmarks"
        case .stopLoading: return "Stop Loading"
        case .findNext: return "Find Next"
        case .findPrevious: return "Find Previous"
        case .toggleExtensionLibrary: return "Toggle Extension Library"
        }
    }

    static let goToSpaceActions: [ShortcutAction] = [.goToSpace1, .goToSpace2, .goToSpace3, .goToSpace4, .goToSpace5, .goToSpace6, .goToSpace7, .goToSpace8, .goToSpace9]

    /// 0-based space for the Go to Space actions.
    var spaceIndex: Int? { Self.goToSpaceActions.firstIndex(of: self) }

    var category: ShortcutCategory {
        switch self {
        case .goBack, .goForward, .refresh, .clearCookiesAndRefresh, .stopLoading:
            return .navigation
        case .newTab, .closeTab, .undoCloseTab, .closeOtherTabs, .nextTab, .previousTab, .goToTab1, .goToTab2, .goToTab3, .goToTab4, .goToTab5, .goToTab6, .goToTab7, .goToTab8, .goToLastTab, .duplicateTab, .togglePinTab, .toggleTopBarAddressView:
            return .tabs
        case .nextSpace, .previousSpace, .goToSpace1, .goToSpace2, .goToSpace3, .goToSpace4, .goToSpace5, .goToSpace6, .goToSpace7, .goToSpace8, .goToSpace9:
            return .spaces
        case .newWindow, .closeWindow, .closeBrowser, .toggleFullScreen:
            return .window
        case .openCommandPalette, .openDevTools, .showUra, .openDevPanel, .pickElement, .viewDownloads, .viewHistory, .bookmarkPage, .showBookmarks, .expandAllFolders:
            return .tools
        case .focusAddressBar, .findInPage, .findNext, .findPrevious:
            return .navigation
        case .zoomIn, .zoomOut, .actualSize:
            return .tools
        case .toggleSidebar:
            return .window
        case .toggleAIAssistant:
            return .tools
        case .togglePictureInPicture:
            return .tools
        case .copyCurrentURL, .printPage:
            return .tools
        case .hardReload:
            return .navigation
        case .muteUnmuteAudio:
            return .tools
        case .installExtension, .toggleExtensionLibrary:
            return .tools
        case .customizeSpaceGradient:
            // Spaces have no colours of their own any more (owner, 2026-12-12); .spaces is the
            // category Settings hides, so a table saved by an older build still decodes.
            return .spaces
        case .organizeTabs:
            return .tools
        }
    }
}

// MARK: - Shortcut Categories
enum ShortcutCategory: String, CaseIterable, Hashable, Codable {
    case navigation = "navigation"
    case tabs = "tabs"
    case spaces = "spaces"
    case window = "window"
    case tools = "tools"

    var displayName: String {
        switch self {
        case .navigation: return "Navigation"
        case .tabs: return "Tabs"
        case .spaces: return "Spaces"
        case .window: return "Window"
        case .tools: return "Tools"
        }
    }

    var icon: String {
        switch self {
        case .navigation: return "arrow.left.arrow.right"
        case .tabs: return "doc.on.doc"
        case .spaces: return "rectangle.3.group"
        case .window: return "macwindow"
        case .tools: return "wrench.and.screwdriver"
        }
    }
}

// MARK: - Key Combination
struct KeyCombination: Hashable, Codable {
    let key: String
    let modifiers: Modifiers

    init(key: String, modifiers: Modifiers = []) {
        self.key = key.lowercased()
        self.modifiers = modifiers
    }

    /// Arrow keys arrive from NSEvent as private-use function-key characters; store and match them by name.
    static func keyName(_ key: String) -> String {
        switch key {
        case "\u{F700}": return "up"
        case "\u{F701}": return "down"
        case "\u{F702}": return "left"
        case "\u{F703}": return "right"
        // An event reads Tab as "\t" (Shift-Tab as backtab) while shortcuts store "tab".
        case "\t", "\u{19}": return "tab"
        default: return key
        }
    }

    /// Menu style: "⌃⌥⇧⌘T".
    var displayString: String {
        let name = Self.keyName(key)
        let symbols = ["up": "↑", "down": "↓", "left": "←", "right": "→", "tab": "⇥", "return": "↩",
                       "delete": "⌫", "escape": "⎋", "space": "Space", "\t": "⇥", "\r": "↩", " ": "Space"]
        return modifiers.displayStrings.joined() + (symbols[name] ?? name.uppercased())
    }

    // For matching with NSEvent
    func matches(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown || event.type == .keyUp else { return false }

        // Try charactersIgnoringModifiers first (for bracket keys like [ ] { })
        // Fall back to characters for regular keys
        let keyWithoutModifiers = Self.keyName(event.charactersIgnoringModifiers?.lowercased() ?? "")
        let keyWithModifiers = Self.keyName(event.characters?.lowercased() ?? "")
        let key = Self.keyName(self.key)

        // Match if either form matches (handles bracket keys on different layouts)
        let keyMatches = (keyWithoutModifiers == key) || (keyWithModifiers == key)

        let modifierMatches =
            (modifiers.contains(.command) == (event.modifierFlags.contains(.command))) &&
            (modifiers.contains(.option) == (event.modifierFlags.contains(.option))) &&
            (modifiers.contains(.control) == (event.modifierFlags.contains(.control))) &&
            (modifiers.contains(.shift) == (event.modifierFlags.contains(.shift)))

        return keyMatches && modifierMatches
    }

    /// Unique hash for O(1) lookup: "cmd+shift+t"
    var lookupKey: String {
        var parts: [String] = []
        if modifiers.contains(.command) { parts.append("cmd") }
        if modifiers.contains(.option) { parts.append("opt") }
        if modifiers.contains(.control) { parts.append("ctrl") }
        if modifiers.contains(.shift) { parts.append("shift") }
        parts.append(Self.keyName(key.lowercased()))
        return parts.joined(separator: "+")
    }

    /// Initialize from NSEvent
    init?(from event: NSEvent) {
        // Use charactersIgnoringModifiers for consistent handling of bracket keys
        // This ensures Cmd+[ works correctly on US keyboards where [ requires Shift
        guard let key = event.charactersIgnoringModifiers?.lowercased(), !key.isEmpty else { return nil }

        var modifiers: Modifiers = []
        if event.modifierFlags.contains(.command) { modifiers.insert(.command) }
        if event.modifierFlags.contains(.option) { modifiers.insert(.option) }
        if event.modifierFlags.contains(.control) { modifiers.insert(.control) }
        if event.modifierFlags.contains(.shift) { modifiers.insert(.shift) }

        self.key = key
        self.modifiers = modifiers
    }
}

// MARK: - Modifiers
struct Modifiers: OptionSet, Hashable, Codable {
    let rawValue: Int

    static let command = Modifiers(rawValue: 1 << 0)
    static let option = Modifiers(rawValue: 1 << 1)
    static let control = Modifiers(rawValue: 1 << 2)
    static let shift = Modifiers(rawValue: 1 << 3)

    var displayStrings: [String] {
        var strings: [String] = []
        if contains(.control) { strings.append("⌃") }
        if contains(.option) { strings.append("⌥") }
        if contains(.shift) { strings.append("⇧") }
        if contains(.command) { strings.append("⌘") }
        return strings
    }
}

// MARK: - Default Shortcuts
extension KeyboardShortcut {
    /// One entry per action and one action per key combination: the manager's table is keyed by
    /// combination, so a second action on the same keys would silently replace the first.
    /// A default that moves also needs an entry in KeyboardShortcutManager.movedDefaults, or
    /// people with a saved table keep the old keys.
    static var defaultShortcuts: [KeyboardShortcut] {
        [
            // Navigation
            KeyboardShortcut(action: .goBack, keyCombination: KeyCombination(key: "[", modifiers: [.command])),
            KeyboardShortcut(action: .goForward, keyCombination: KeyCombination(key: "]", modifiers: [.command])),
            KeyboardShortcut(action: .refresh, keyCombination: KeyCombination(key: "r", modifiers: [.command])),

            // Tab Management
            KeyboardShortcut(action: .newTab, keyCombination: KeyCombination(key: "t", modifiers: [.command])),
            KeyboardShortcut(action: .closeTab, keyCombination: KeyCombination(key: "w", modifiers: [.command])),
            KeyboardShortcut(action: .undoCloseTab, keyCombination: KeyCombination(key: "z", modifiers: [.command])),
            KeyboardShortcut(action: .nextTab, keyCombination: KeyCombination(key: "tab", modifiers: [.control])),
            KeyboardShortcut(action: .previousTab, keyCombination: KeyCombination(key: "tab", modifiers: [.control, .shift])),
            KeyboardShortcut(action: .goToTab1, keyCombination: KeyCombination(key: "1", modifiers: [.command])),
            KeyboardShortcut(action: .goToTab2, keyCombination: KeyCombination(key: "2", modifiers: [.command])),
            KeyboardShortcut(action: .goToTab3, keyCombination: KeyCombination(key: "3", modifiers: [.command])),
            KeyboardShortcut(action: .goToTab4, keyCombination: KeyCombination(key: "4", modifiers: [.command])),
            KeyboardShortcut(action: .goToTab5, keyCombination: KeyCombination(key: "5", modifiers: [.command])),
            KeyboardShortcut(action: .goToTab6, keyCombination: KeyCombination(key: "6", modifiers: [.command])),
            KeyboardShortcut(action: .goToTab7, keyCombination: KeyCombination(key: "7", modifiers: [.command])),
            KeyboardShortcut(action: .goToTab8, keyCombination: KeyCombination(key: "8", modifiers: [.command])),
            KeyboardShortcut(action: .goToLastTab, keyCombination: KeyCombination(key: "9", modifiers: [.command])),
            KeyboardShortcut(action: .toggleTopBarAddressView, keyCombination: KeyCombination(key: "t", modifiers: [.command, .option])),

            // Window Management
            KeyboardShortcut(action: .newWindow, keyCombination: KeyCombination(key: "n", modifiers: [.command])),
            KeyboardShortcut(action: .closeWindow, keyCombination: KeyCombination(key: "w", modifiers: [.command, .shift])),
            KeyboardShortcut(action: .closeOtherTabs, keyCombination: KeyCombination(key: "w", modifiers: [.command, .option])),
            KeyboardShortcut(action: .togglePinTab, keyCombination: KeyCombination(key: "d", modifiers: [.command])),
            KeyboardShortcut(action: .closeBrowser, keyCombination: KeyCombination(key: "q", modifiers: [.command])),
            KeyboardShortcut(action: .toggleFullScreen, keyCombination: KeyCombination(key: "f", modifiers: [.command, .control])),
            KeyboardShortcut(action: .toggleSidebar, keyCombination: KeyCombination(key: "s", modifiers: [.command])),
            .unbound(.customizeSpaceGradient),

            // Tools & Features
            // Cmd+T and Cmd+L already open the palette. Cmd+Shift+P stays with Picture in Picture,
            // which is what those keys have been doing.
            .unbound(.openCommandPalette),
            KeyboardShortcut(action: .togglePictureInPicture, keyCombination: KeyCombination(key: "p", modifiers: [.command, .shift])),
            KeyboardShortcut(action: .openDevTools, keyCombination: KeyCombination(key: "i", modifiers: [.command, .option])),
            KeyboardShortcut(action: .showUra, keyCombination: KeyCombination(key: "u", modifiers: [.command, .shift])),
            KeyboardShortcut(action: .viewDownloads, keyCombination: KeyCombination(key: "j", modifiers: [.command, .shift])),
            KeyboardShortcut(action: .viewHistory, keyCombination: KeyCombination(key: "y", modifiers: [.command])),
            // Bookmarks are on B (owner, 2026-12-13): ⌘B shows them (a page that is typing keeps it, for Bold), ⇧⌘B adds the page.
            KeyboardShortcut(action: .bookmarkPage, keyCombination: KeyCombination(key: "b", modifiers: [.command, .shift])),
            KeyboardShortcut(action: .showBookmarks, keyCombination: KeyCombination(key: "b", modifiers: [.command])),
            // Cmd+Shift+E belongs to the extension library, as its menu item has always said.
            KeyboardShortcut(action: .toggleExtensionLibrary, keyCombination: KeyCombination(key: "e", modifiers: [.command, .shift])),
            .unbound(.installExtension),
            .unbound(.expandAllFolders),

            // Address bar and find
            KeyboardShortcut(action: .focusAddressBar, keyCombination: KeyCombination(key: "l", modifiers: [.command])),
            KeyboardShortcut(action: .findInPage, keyCombination: KeyCombination(key: "f", modifiers: [.command])),
            KeyboardShortcut(action: .findNext, keyCombination: KeyCombination(key: "g", modifiers: [.command])),
            KeyboardShortcut(action: .findPrevious, keyCombination: KeyCombination(key: "g", modifiers: [.command, .shift])),
            KeyboardShortcut(action: .zoomIn, keyCombination: KeyCombination(key: "+", modifiers: [.command])),
            KeyboardShortcut(action: .zoomOut, keyCombination: KeyCombination(key: "-", modifiers: [.command])),
            KeyboardShortcut(action: .actualSize, keyCombination: KeyCombination(key: "0", modifiers: [.command])),

            // Page
            KeyboardShortcut(action: .copyCurrentURL, keyCombination: KeyCombination(key: "c", modifiers: [.command, .shift])),
            KeyboardShortcut(action: .printPage, keyCombination: KeyCombination(key: "p", modifiers: [.command])),
            KeyboardShortcut(action: .hardReload, keyCombination: KeyCombination(key: "r", modifiers: [.command, .shift])),
            // Cmd+M minimises the window, as in every Mac app. Safari has no mute shortcut.
            KeyboardShortcut(action: .muteUnmuteAudio, keyCombination: KeyCombination(key: "m", modifiers: [.control])),
            KeyboardShortcut(action: .stopLoading, keyCombination: KeyCombination(key: ".", modifiers: [.command]))
        ]
    }

    /// Extra fixed keys for an action that already has its own, the way Safari offers several
    /// ways to change tab. Keyed by lookup key. A combination in the user's table always wins.
    /// Shift turns the bracket keys into braces on a US keyboard, so both spellings are listed.
    static let aliases: [String: ShortcutAction] = [
        "cmd+shift+]": .nextTab,
        "cmd+shift+}": .nextTab,
        "cmd+shift+[": .previousTab,
        "cmd+shift+{": .previousTab,
        // These were Next and Previous Space, which have nothing to switch between.
        "cmd+opt+right": .nextTab,
        "cmd+opt+left": .previousTab,
    ]
}
