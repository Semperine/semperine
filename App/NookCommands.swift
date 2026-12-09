// Licensed under GPL-3.0. See LICENSE.
//
//  NookCommands.swift
//  Nook
//
//  Menu bar commands for the Nook browser application
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit
import NookWeb

struct NookCommands: Commands {
    let browserManager: BrowserManager
    let windowRegistry: WindowRegistry
    let shortcutManager: KeyboardShortcutManager
    @Environment(\.openSettings) private var openSettings
    @Environment(\.nookSettings) var nookSettings

    init(browserManager: BrowserManager, windowRegistry: WindowRegistry, shortcutManager: KeyboardShortcutManager) {
        self.browserManager = browserManager
        self.windowRegistry = windowRegistry
        self.shortcutManager = shortcutManager
    }

    // MARK: - Dynamic Keyboard Shortcuts

    /// Returns the key equivalent for a given action, or nil if disabled
    private func keyEquivalent(for action: ShortcutAction) -> KeyEquivalent? {
        guard let shortcut = shortcutManager.shortcut(for: action),
              shortcut.isEnabled else { return nil }
        // Handle special keys
        switch shortcut.keyCombination.key.lowercased() {
        case "return", "enter": return .return
        case "escape", "esc": return .escape
        case "delete", "backspace": return .delete
        case "tab": return .tab
        case "space": return .space
        case "up", "uparrow": return .upArrow
        case "down", "downarrow": return .downArrow
        case "left", "leftarrow": return .leftArrow
        case "right", "rightarrow": return .rightArrow
        case "home": return .home
        case "end": return .end
        case "pageup": return .pageUp
        case "pagedown": return .pageDown
        case "clear": return .clear
        default:
            // Handle single character keys
            if shortcut.keyCombination.key.count == 1,
               let char = shortcut.keyCombination.key.first {
                return KeyEquivalent(char)
            }
            return nil
        }
    }

    /// Returns the event modifiers for a given action
    private func eventModifiers(for action: ShortcutAction) -> EventModifiers {
        guard let shortcut = shortcutManager.shortcut(for: action),
              shortcut.isEnabled else { return [] }
        var modifiers: EventModifiers = []
        if shortcut.keyCombination.modifiers.contains(.command) { modifiers.insert(.command) }
        if shortcut.keyCombination.modifiers.contains(.shift) { modifiers.insert(.shift) }
        if shortcut.keyCombination.modifiers.contains(.option) { modifiers.insert(.option) }
        if shortcut.keyCombination.modifiers.contains(.control) { modifiers.insert(.control) }
        return modifiers
    }

    /// View extension to apply dynamic keyboard shortcut if enabled
    private func dynamicShortcut(_ action: ShortcutAction) -> some ViewModifier {
        DynamicShortcutModifier(
            keyEquivalent: keyEquivalent(for: action),
            modifiers: eventModifiers(for: action)
        )
    }

    // MARK: - Actions

    /// The browser window, when it is the one in front. Nil with Settings or a mini window in front.
    private var frontBrowserWindow: BrowserWindowState? {
        guard let window = windowRegistry.activeWindow, let keyWindow = NSApp.keyWindow, window.window === keyWindow else { return nil }
        return window
    }

    private func closeTab() {
        guard let window = frontBrowserWindow else {
            NSApp.keyWindow?.performClose(nil)
            return
        }
        guard !window.isCommandPaletteVisible else { return }
        // With no tab open, Cmd+W closes the window.
        if window.selectedItemID == nil {
            window.window?.performClose(nil)
        } else {
            browserManager.tabs.closeSelected(in: window)
        }
    }

    private func closeWindow() {
        if frontBrowserWindow != nil {
            browserManager.closeActiveWindow()
        } else {
            NSApp.keyWindow?.performClose(nil)
        }
    }

    /// Loads what is on the clipboard: an address is opened, anything else is searched for.
    /// The clipboard is read here, when the person asks, and at no other time.
    private func pasteAndGo() {
        let clipboard = NSPasteboard.general.string(forType: .string) ?? ""
        let pasted = clipboard.split(whereSeparator: \.isNewline).first.map(String.init)?
            .trimmingCharacters(in: .whitespaces) ?? ""
        guard !pasted.isEmpty else { return }
        if let session = browserManager.tabs.activeWindowSession {
            session.navigate(to: pasted)
            return
        }
        let template = nookSettings.resolvedSearchEngineTemplate
        guard let url = URL(string: normalizeURL(pasted, queryTemplate: template)),
              let window = browserManager.openBrowserWindow() else { return }
        browserManager.tabs.open(url: url, in: window, placement: .newTab)
    }

    private func clearHistoryAfterConfirming() {
        let alert = NSAlert()
        alert.messageText = "Clear your browsing history?"
        alert.informativeText = "Every page in History is removed. This cannot be undone."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Clear History")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        browserManager.historyManager.clearAllHistory()
        browserManager.tabs.clearClosedTabs()
    }

    var body: some Commands {
        // Grouped because a commands builder takes ten children at most.
        Group {
            CommandGroup(replacing: .newItem) {}
            // The stock item only says "Help isn't available". The menu keeps its search field.
            CommandGroup(replacing: .help) {}

            // The Settings scene supplies the standard Settings… item at ⌘,
            CommandGroup(after: .appSettings) {
                Button("Import from another Browser") {
                    browserManager.dialogManager.showDialog(
                        BrowserImportDialog(
                            onCancel: {
                                browserManager.dialogManager.closeDialog()
                            }
                        )
                    )
                }
            }

            // Replace the standard Quit menu item to route through showQuitDialog(),
            // which respects the "warn before quitting" setting
            CommandGroup(replacing: .appTermination) {
                Button("Quit Semperine") {
                    browserManager.showQuitDialog()
                }
                .keyboardShortcut("q", modifiers: .command)
            }

            // App Menu Section (under Nook)
            CommandGroup(after: .appInfo) {
                Divider()
                Button("Make Semperine Default Browser") {
                    browserManager.setAsDefaultBrowser()
                }
            }
        }

        // Edit Section
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") {
                if KeyboardShortcutManager.textHasFocus, NSApp.keyWindow?.firstResponder?.undoManager?.canUndo == true {
                    NSApp.sendAction(Selector(("undo:")), to: nil, from: nil)
                } else if let window = windowRegistry.activeWindow {
                    browserManager.tabs.reopenLastClosed(in: window)
                }
            }
            .modifier(dynamicShortcut(.undoCloseTab))

            Button("Redo") {
                NSApp.sendAction(Selector(("redo:")), to: nil, from: nil)
            }
            .keyboardShortcut("z", modifiers: [.command, .shift])
        }

        CommandGroup(after: .pasteboard) {
            Button("Paste and Go") {
                pasteAndGo()
            }
        }

        // File Section
        CommandGroup(after: .newItem) {
            Button("New Tab") {
                windowRegistry.activeWindow?.commandPalette?.open()
            }
            .modifier(dynamicShortcut(.newTab))
            Button(browserManager.pinToggleIsPin == false ? "Unpin Tab" : "Pin Tab") {
                browserManager.togglePinCurrentTab()
            }
            .modifier(dynamicShortcut(.togglePinTab))
            .disabled(browserManager.pinToggleIsPin == nil)

            Button("New Window") {
                browserManager.createNewWindow()
            }
            .modifier(dynamicShortcut(.newWindow))
            
            Button("New Incognito Window") {
                browserManager.createIncognitoWindow()
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            
            Divider()
            Button("Open File…") {
                PageFiles.openFiles(browserManager: browserManager)
            }
            .keyboardShortcut("o", modifiers: .command)

            Button("Open Location…") {
                let currentURL = browserManager.tabs.activeWindowSession?.url.absoluteString ?? ""
                windowRegistry.activeWindow?.commandPalette?.open(prefill: currentURL, navigateCurrentTab: true)
            }
            .modifier(dynamicShortcut(.focusAddressBar))
            .disabled(browserManager.tabs.activeWindowSession == nil)

            Button("Copy Current URL") {
                browserManager.copyCurrentURL()
            }
            .modifier(dynamicShortcut(.copyCurrentURL))
            .disabled(browserManager.tabs.activeWindowSession == nil)
        }

        // Replaces the stock Close item, so Close Tab has to close whatever other window is in
        // front (Settings, a mini window) the way that item did.
        CommandGroup(replacing: .saveItem) {
            Button("Close Tab") {
                closeTab()
            }
            .modifier(dynamicShortcut(.closeTab))

            Button("Close Window") {
                closeWindow()
            }
            .modifier(dynamicShortcut(.closeWindow))

            Divider()

            // Cmd+S toggles the sidebar here, so saving takes Option as well.
            Button("Save Page As…") {
                PageFiles.export(.webArchive, browserManager: browserManager, windowRegistry: windowRegistry)
            }
            .keyboardShortcut("s", modifiers: [.command, .option])
            .disabled(browserManager.tabs.activeWindowSession == nil)

            Button("Export as PDF…") {
                PageFiles.export(.pdf, browserManager: browserManager, windowRegistry: windowRegistry)
            }
            .disabled(browserManager.tabs.activeWindowSession == nil)

            Divider()

            Button("Print…") {
                browserManager.printCurrentPage()
            }
            .modifier(dynamicShortcut(.printPage))
            .disabled(browserManager.tabs.activeWindowSession == nil)
        }

        // Sidebar commands
        CommandGroup(after: .sidebar) {
            Button("Toggle Sidebar") {
                browserManager.toggleSidebar()
            }
            .modifier(dynamicShortcut(.toggleSidebar))

            Button(browserManager.tabs.activeWindowSession?.isReaderShown == true ? "Hide Reader" : "Show Reader") {
                browserManager.tabs.activeWindowSession?.toggleReader()
            }
            .keyboardShortcut("r", modifiers: [.control, .command])
            .disabled(browserManager.tabs.activeWindowSession?.canTranslate != true)

            Button("Toggle Picture in Picture") {
                browserManager.tabs.activeWindowSession?.requestPictureInPicture()
            }
            .modifier(dynamicShortcut(.togglePictureInPicture))
            .disabled(
                browserManager.tabs.activeWindowSession == nil
                    || !(browserManager.tabs.activeWindowSession.map { $0.hasVideoContent || $0.hasPiPActive } ?? false)
            )

            Divider()

            Button("Collapse All Folders") {
                if let spaceID = windowRegistry.activeWindow?.spaceID {
                    browserManager.tabs.setAllFolders(open: false, space: spaceID)
                }
            }
            .disabled(windowRegistry.activeWindow?.spaceID == nil)

            Button("Expand All Folders") {
                if let spaceID = windowRegistry.activeWindow?.spaceID {
                    browserManager.tabs.setAllFolders(open: true, space: spaceID)
                }
            }
            .modifier(dynamicShortcut(.expandAllFolders))
            .disabled(windowRegistry.activeWindow?.spaceID == nil)
        }

        // View commands
        CommandGroup(after: .toolbar) {

            Button("Find in Page") {
                browserManager.showFindBar()
            }
            .modifier(dynamicShortcut(.findInPage))
            .disabled(browserManager.tabs.activeWindowSession == nil)

            Button("Find Next") {
                browserManager.findManager.step(forward: true, in: browserManager.tabs.activeWindowSession)
            }
            .modifier(dynamicShortcut(.findNext))
            .disabled(browserManager.tabs.activeWindowSession == nil)

            Button("Find Previous") {
                browserManager.findManager.step(forward: false, in: browserManager.tabs.activeWindowSession)
            }
            .modifier(dynamicShortcut(.findPrevious))
            .disabled(browserManager.tabs.activeWindowSession == nil)

            Button("Reload Page") {
                browserManager.tabs.activeWindowSession?.refresh()
            }
            .modifier(dynamicShortcut(.refresh))
            .disabled(browserManager.tabs.activeWindowSession == nil)

            Button("Stop Loading") {
                browserManager.stopLoadingCurrentPage()
            }
            .modifier(dynamicShortcut(.stopLoading))
            .disabled(browserManager.tabs.activeWindowSession?.isLoading != true)

            Button("Reload with Standard Fingerprinting Protection") {
                browserManager.tabs.activeWindowSession?.reloadWithoutEnhancedFingerprintingProtection()
            }
            .disabled(browserManager.tabs.activeWindowSession?.usesEnhancedFingerprintingProtection != true)

            Button(browserManager.tabs.activeWindowSession?.isTranslated == true ? "Show Original" : "Translate Page") {
                browserManager.tabs.activeWindowSession?.toggleTranslation()
            }
            .modifier(dynamicShortcut(.toggleTopBarAddressView))
            .disabled(browserManager.tabs.activeWindowSession?.canTranslate != true)

            Divider()

            Button("Zoom In") {
                browserManager.zoomInCurrentTab()
            }
            .modifier(dynamicShortcut(.zoomIn))
            .disabled(browserManager.tabs.activeWindowSession == nil)

            Button("Zoom Out") {
                browserManager.zoomOutCurrentTab()
            }
            .modifier(dynamicShortcut(.zoomOut))
            .disabled(browserManager.tabs.activeWindowSession == nil)

            Button("Actual Size") {
                browserManager.resetZoomCurrentTab()
            }
            .modifier(dynamicShortcut(.actualSize))
            .disabled(browserManager.tabs.activeWindowSession == nil)

            Divider()

            Button("Hard Reload (Ignore Cache)") {
                browserManager.hardReloadCurrentPage()
            }
            .modifier(dynamicShortcut(.hardReload))
            .disabled(browserManager.tabs.activeWindowSession == nil)

            Divider()

            Button("Web Inspector") {
                browserManager.openWebInspector()
            }
            .modifier(dynamicShortcut(.openDevTools))
            .disabled(browserManager.tabs.activeWindowSession == nil)

            Button("View Page Source") {
                if let window = windowRegistry.activeWindow, let session = browserManager.tabs.controllableSession(in: window) {
                    (browserManager.getWebView(for: session.itemID, in: window.id) as? FocusableWKWebView)?.showPageSource()
                }
            }
            .disabled(browserManager.tabs.activeWindowSession == nil)

            if nookSettings.developerModeEnabled {
                Button("Developer Panel") {
                    browserManager.toggleDevPanel(.console)
                }
                .modifier(dynamicShortcut(.openDevPanel))

                Button("Pick Element") {
                    browserManager.startElementPicker()
                }
                .modifier(dynamicShortcut(.pickElement))
                .disabled(browserManager.tabs.activeWindowSession == nil)
            }

            Divider()

            Button(browserManager.tabs.activeWindowSession?.isAudioMuted == true ? "Unmute Audio" : "Mute Audio") {
                browserManager.tabs.activeWindowSession?.toggleMute()
            }
            .modifier(dynamicShortcut(.muteUnmuteAudio))
            .disabled(
                browserManager.tabs.activeWindowSession == nil
                    || browserManager.tabs.activeWindowSession?.hasAudioContent != true)
        }

        Group {
            CommandMenu("History") {
                Button("Show History") {
                    browserManager.showHistory()
                }
                .modifier(dynamicShortcut(.viewHistory))

                Divider()

                Button("Back") {
                    if let window = windowRegistry.activeWindow, let session = browserManager.tabs.controllableSession(in: window) {
                        session.goBack(in: browserManager.getWebView(for: session.itemID, in: window.id))
                    }
                }
                .modifier(dynamicShortcut(.goBack))
                .disabled(browserManager.tabs.activeWindowSession?.canGoBackOrReturn != true)

                Button("Forward") {
                    if let window = windowRegistry.activeWindow, let session = browserManager.tabs.controllableSession(in: window),
                       let webView = browserManager.getWebView(for: session.itemID, in: window.id), webView.canGoForward {
                        webView.goForward()
                    }
                }
                .modifier(dynamicShortcut(.goForward))
                .disabled(browserManager.tabs.activeWindowSession?.canGoForward != true)

                Divider()

                Button("Reopen Closed Tab") {
                    if let window = windowRegistry.activeWindow { browserManager.tabs.reopenLastClosed(in: window) }
                }
                .keyboardShortcut("t", modifiers: [.command, .shift])

                Divider()

                Button("Clear History…") {
                    clearHistoryAfterConfirming()
                }
            }

            CommandMenu("Privacy") {
                Menu("Clear Cookies") {
                    Button("Clear Cookies for Current Site") {
                        browserManager.clearCurrentPageCookies()
                    }
                    .disabled(browserManager.tabs.activeWindowSession?.url.host == nil)

                    Button("Clear Expired Cookies") {
                        browserManager.clearExpiredCookies()
                    }

                    Divider()

                    Button("Clear All Cookies") {
                        browserManager.clearAllCookies()
                    }

                }

                Menu("Clear Cache") {
                    Button("Clear Cache for Current Site") {
                        browserManager.clearCurrentPageCache()
                    }
                    .disabled(browserManager.tabs.activeWindowSession?.url.host == nil)

                    Button("Clear Disk Cache") {
                        browserManager.clearDiskCache()
                    }

                    Button("Clear Memory Cache") {
                        browserManager.clearMemoryCache()
                    }

                    Divider()

                    Button("Clear All Cache") {
                        browserManager.clearAllCache()
                    }

                    Divider()

                    Button("Clear Site Storage and Databases") {
                        browserManager.clearPersonalDataCache()
                    }

                    Button("Clear Favicon Cache") {
                        browserManager.clearFaviconCache()
                    }
                }

                Divider()

                Button("Clear Browsing History…") {
                    clearHistoryAfterConfirming()
                }

                // As on the phone: every space's store, sparing the sites in favorites and pinned tabs.
                Button("Clear Website Data") {
                    Task {
                        let tabs = browserManager.tabs
                        await tabs.clearWebsiteData(keeping: tabs.keptHosts)
                    }
                }
            }

            CommandMenu("Extensions") {
                Button("Toggle Extension Library") {
                    browserManager.toggleExtensionLibrary()
                }
                .modifier(dynamicShortcut(.toggleExtensionLibrary))

                Divider()

                Button("Install Extension...") {
                    browserManager.showExtensionInstallDialog()
                }
                .modifier(dynamicShortcut(.installExtension))

                Button("Manage Extensions...") {
                    SettingsNavigation.shared.currentSettingsTab = .extensions
                    openSettings()
                }

                Divider()

                Button("Chrome Web Store") {
                    browserManager.tabs.activeWindowSession?.load(URL(string: "https://chromewebstore.google.com")!)
                }

                #if DEBUG
                Divider()
                Button("Open Popup Console") {
                    browserManager.extensionManager(for: nil)?.showPopupConsole()
                }
                #endif
            }

        }
    }
}

// MARK: - Opening and Saving Files

/// File > Open File, Save Page As and Export as PDF. Every path comes from a panel the person
/// answered, so nothing is read or written that they did not pick.
@MainActor
private enum PageFiles {
    enum Format {
        case webArchive, pdf

        var contentType: UTType { self == .pdf ? .pdf : .webArchive }
    }

    /// Opens each chosen file in a new tab.
    static func openFiles(browserManager: BrowserManager) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        // .image covers SVG, .html covers XHTML.
        panel.allowedContentTypes = [.html, .pdf, .image, .webArchive, .plainText]
        guard panel.runModal() == .OK, !panel.urls.isEmpty,
              let window = browserManager.openBrowserWindow() else { return }
        for url in panel.urls where url.isFileURL {
            browserManager.tabs.open(url: url, in: window, placement: .newTab)
        }
    }

    /// Asks where to save, then writes the active page there as a web archive or a PDF.
    static func export(_ format: Format, browserManager: BrowserManager, windowRegistry: WindowRegistry) {
        guard let window = windowRegistry.activeWindow,
              let session = browserManager.tabs.controllableSession(in: window),
              let webView = browserManager.getWebView(for: session.itemID, in: window.id) else { return }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [format.contentType]
        panel.canCreateDirectories = true
        let title = (webView.title?.isEmpty == false ? webView.title : session.url.host) ?? "Untitled"
        panel.nameFieldStringValue = title.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")

        let save: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let destination = panel.url else { return }
            let write: @MainActor @Sendable (Result<Data, Error>) -> Void = { result in
                do {
                    try result.get().write(to: destination, options: .atomic)
                } catch {
                    let alert = NSAlert(error: error)
                    alert.messageText = "The page could not be saved."
                    alert.informativeText = error.localizedDescription
                    alert.runModal()
                }
            }
            switch format {
            case .webArchive: webView.createWebArchiveData(completionHandler: write)
            case .pdf: webView.createPDF(completionHandler: write)
            }
        }
        if let host = window.window {
            panel.beginSheetModal(for: host, completionHandler: save)
        } else {
            save(panel.runModal())
        }
    }
}

// MARK: - Dynamic Shortcut Modifier

/// View modifier that conditionally applies a keyboard shortcut based on user preferences
struct DynamicShortcutModifier: ViewModifier {
    let keyEquivalent: KeyEquivalent?
    let modifiers: EventModifiers

    func body(content: Content) -> some View {
        if let keyEquivalent = keyEquivalent {
            content.keyboardShortcut(keyEquivalent, modifiers: modifiers)
        } else {
            content
        }
    }
}
