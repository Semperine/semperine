// Licensed under GPL-3.0. See LICENSE.
//
//  AppDelegate.swift
//  Nook
//
//  Application lifecycle delegate handling app termination and URL events
//

import AppKit
import OSLog
import WebKit
import NookWeb

/// Handles application-level lifecycle events and coordinates app termination
///
/// Key responsibilities:
/// - **URL Handling**: Opens external URLs (e.g., from other apps, custom URL schemes)
/// - **Mouse Button Events**: Maps mouse buttons 2/3/4 to command palette, back, and forward
/// - **App Termination**: Coordinates graceful shutdown with data persistence
///
/// The termination flow uses async persistence to avoid MainActor deadlocks:
/// 1. Returns `.terminateLater` immediately
/// 2. Persists tab snapshots atomically
/// 3. Saves SwiftData context
/// 4. Cleans up WKWebView processes
/// 5. Replies with terminate approval
class AppDelegate: NSObject, NSApplicationDelegate {
    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "Nook", category: "AppTermination")

    // TEMPORARY: Reference to BrowserManager for coordinating browser operations
    // TODO: Replace with direct access to independent managers (TabsController, etc.)
    weak var browserManager: BrowserManager?

    // Window registry for accessing active window state
    weak var windowRegistry: WindowRegistry?

    private let urlEventClass = AEEventClass(kInternetEventClass)
    private let urlEventID = AEEventID(kAEGetURL)
    private var mouseEventMonitor: Any?
    private var wakeObserver: Any?
    private let userDefaults = UserDefaults.standard
    private var pendingURLs: [URL] = []
    


    // MARK: - Application Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupURLEventHandling()
        Self.removeTemporaryPDFs()
        // Hands-off checks, as on the phone: `open -a Semperine --args -NookStartURL <url>` opens
        // that page the way a link from another app would, so a check never has to touch the
        // owner's own tabs.
        if let start = UserDefaults.standard.string(forKey: "NookStartURL"), let url = URL(string: start),
           ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
            #if DEBUG
            // `-NookStartPrivate YES` as well opens it in a new private window, as on the phone.
            startsPrivate = UserDefaults.standard.bool(forKey: "NookStartPrivate")
            #endif
            handleIncoming(url: url)
        }
        // Seen once: a launch that came up with no window at all, and so with nothing running.
        // Reopening the app is what brought it back, so do that if it happens again.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self, self.browserManager == nil, !NSApp.windows.contains(where: \.isVisible) else { return }
            AppDelegate.log.error("Launch finished with no window; reopening")
            NSWorkspace.shared.open(Bundle.main.bundleURL)
        }
        setupMouseButtonHandling()
        setupSleepWakeHandling()
        let didFinishOnboarding = userDefaults.bool(forKey: "settings.didFinishOnboarding")

        if let window = NSApplication.shared.windows.first {
            // Always hide titlebar text immediately to prevent flash during transitions
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden

            if !didFinishOnboarding {
                window.setContentSize(NSSize(width: 1200, height: 720))
                window.center()
                NSApp.activate(ignoringOtherApps: true)
            }
        }
    }

    /// Observes system wake notifications and resets crash counters on all tabs.
    ///
    /// When the system wakes from sleep, launchservicesd and other XPC services need
    /// a few seconds to fully restart. During this window, new WebContent processes crash
    /// immediately with XPC_ERROR_CONNECTION_INVALID. We reset crash counters on wake so
    /// the exponential backoff in webViewWebContentProcessDidTerminate starts fresh and
    /// the delayed reload eventually succeeds once XPC services are stable.
    private func setupSleepWakeHandling() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleSystemWake()
        }
    }

    private func handleSystemWake() {
        AppDelegate.log.info("System woke from sleep — resetting web process crash counters")
        // Reset crash counters so tabs get fresh backoff windows after wake.
        // Tabs that were mid-crash-loop before sleep will retry with a clean slate.
        // Called on the main queue (per NSWorkspace notification delivery), so MainActor access is safe.
        MainActor.assumeIsolated {
            guard let manager = browserManager else { return }
            for session in manager.tabs.sessions {
                session.webProcessCrashCount = 0
                session.lastWebProcessCrashDate = .distantPast
            }
        }
    }

    /// Registers handler for external URL events (e.g., clicking links from other apps)
    private func setupURLEventHandling() {
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleGetURLEvent(_:withReplyEvent:)),
            forEventClass: urlEventClass,
            andEventID: urlEventID
        )
    }

    /// Sets up global mouse button event monitoring for extra physical mouse buttons
    ///
    /// Many mice have extra buttons beyond left/right click. This maps them to browser actions:
    /// - **Button 2** (middle click/scroll wheel button): resets a hovered pinned tab to its
    ///   URL, closes a hovered sidebar tab, is left to the page when it lands on web content,
    ///   and otherwise opens the command palette
    /// - **Button 3** (typically a side button labeled "Back"): Navigate back in history, or
    ///   to the previous space when the pointer is over the sidebar
    /// - **Button 4** (typically a side button labeled "Forward"): Navigate forward in history,
    ///   or to the next space when the pointer is over the sidebar
    ///
    /// This is common in browsers - side buttons on gaming/office mice are often used for navigation.
    private func setupMouseButtonHandling() {
        mouseEventMonitor = NSEvent.addLocalMonitorForEvents(matching: .otherMouseDown) {
            [weak self] event in
            guard let self = self,
                  let manager = self.browserManager,
                  let registry = self.windowRegistry else { return event }

            // Mouse events are delivered on the main thread, so we can safely assume main actor isolation
            MainActor.assumeIsolated {
                let eventWindowState = registry.windows.values.first(where: { $0.window === event.window })
                switch event.buttonNumber {
                case 2:  // Middle mouse button
                    if let hoveredId = manager.hoveredPinnedTabId, manager.tabs.item(hoveredId)?.url != nil {
                        manager.tabs.resetToHome(hoveredId)
                    } else if let hoveredId = eventWindowState?.hoveredItemID {
                        // Middle click closes a sidebar tab, the same way Cmd+W does: a
                        // pinned tab or favorite keeps its place, a regular tab goes to
                        // the reopen history.
                        manager.tabs.closeAsking(hoveredId)
                    } else if Self.isOverWebContent(event) {
                        // The page's own auxclick handler opens the link, if there is one.
                        // Claiming the click here would open the palette on top of it.
                        break
                    } else {
                        registry.activeWindow?.commandPalette?.open()
                    }
                case 3:  // Back button
                    if let eventWindowState, eventWindowState.isSidebarHovered, !Self.isOverWebContent(event),
                       manager.tabs.selectPreviousSpace(in: eventWindowState) {
                        return
                    }
                    guard let windowState = registry.activeWindow,
                          let session = manager.tabs.controllableSession(in: windowState)
                    else {
                        return
                    }
                    session.goBack(in: manager.getWebView(for: session.itemID, in: windowState.id))
                case 4:  // Forward button
                    if let eventWindowState, eventWindowState.isSidebarHovered, !Self.isOverWebContent(event),
                       manager.tabs.selectNextSpace(in: eventWindowState) {
                        return
                    }
                    guard
                        let windowState = registry.activeWindow,
                        let itemID = windowState.selectedItemID,
                        let webView = manager.getWebView(for: itemID, in: windowState.id)
                    else {
                        return
                    }
                    webView.goForward()
                default:
                    break
                }
            }
            return event
        }
    }

    /// Whether a mouse event landed inside page content rather than Nook's own chrome.
    /// Used to leave middle clicks over a page to the page's link handler, and to keep the
    /// side buttons over a page on history.
    private static func isOverWebContent(_ event: NSEvent) -> Bool {
        guard let contentView = event.window?.contentView else { return false }
        var view = contentView.hitTest(event.locationInWindow)
        while let current = view {
            if current is WKWebView { return true }
            view = current.superview
        }
        return false
    }

    /// Handles URLs opened from external sources (e.g., Finder, other apps)
    func application(_ application: NSApplication, open urls: [URL]) {
        // Same guard as handleGetURLEvent, plus file: for documents opened from Finder.
        urls.filter { ["http", "https", "file"].contains($0.scheme?.lowercased() ?? "") }
            .compactMap { url -> URL? in
                // A link file stands for the page it names. It is never shown as a document,
                // and one that names anything but a web page opens nothing.
                Self.linkFileExtensions.contains(url.pathExtension.lowercased()) && url.isFileURL
                    ? Self.webLink(inLinkFile: url) : url
            }
            .forEach { handleIncoming(url: $0) }
    }

    /// Finder's link files: .webloc and .inetloc from macOS, .url from Windows.
    private static let linkFileExtensions: Set<String> = ["webloc", "inetloc", "url"]

    /// The http or https address a link file holds, nil for any other scheme or an unreadable file.
    /// A link file can name file:, javascript: or any app's scheme, and it may have come from
    /// anywhere, so only web addresses get through.
    static func webLink(inLinkFile file: URL) -> URL? {
        // Link files are a few hundred bytes. Anything large is not one.
        guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 64 * 1024,
              let data = try? Data(contentsOf: file) else { return nil }

        var address: String?
        if let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] {
            // .webloc and .inetloc: a property list with a URL key.
            address = plist["URL"] as? String
        } else if let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) {
            // .url: an INI file with a URL= line under [InternetShortcut].
            address = text.split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .first { $0.lowercased().hasPrefix("url=") }
                .map { String($0.dropFirst(4)) }
        }

        guard let address = address?.trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: address),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              url.host?.isEmpty == false else {
            AppDelegate.log.info("Ignored a link file that does not name a web page")
            return nil
        }
        return url
    }

    // MARK: - Application Termination

    /// Saves tab state and SwiftData synchronously, then lets the app quit.
    ///
    /// Every quit path (Cmd+Q with or without the warning, Dock, logout, restart) comes
    /// through here, so this is the one place that guarantees the final save. Pages are not
    /// closed first: the WebContent processes exit with the app anyway.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if let count = browserManager?.downloadManager.activeDownloads.count, count > 0 {
            let alert = NSAlert()
            alert.messageText = "Quit while downloading?"
            alert.informativeText = count == 1 ? "1 download will stop." : "\(count) downloads will stop."
            alert.addButton(withTitle: "Quit")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() != .alertFirstButtonReturn { return .terminateCancel }
        }
        let start = CFAbsoluteTimeGetCurrent()
        if let manager = browserManager {
            manager.tabs.flushSync()
            manager.tabs.syncEngine?.flushForTermination()
            do {
                try manager.modelContext.save()
            } catch {
                AppDelegate.log.error("Context save at quit failed: \(String(describing: error), privacy: .public)")
            }
        } else {
            do {
                try Persistence.shared.container.mainContext.save()
            } catch {
                AppDelegate.log.error("Fallback save without BrowserManager failed: \(String(describing: error), privacy: .public)")
            }
        }
        AppDelegate.log.info("Quit save finished in \(String(format: "%.3f", CFAbsoluteTimeGetCurrent() - start))s")
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Saving happens in applicationShouldTerminate; this only stops child processes.
        AppDelegate.log.info("applicationWillTerminate called")

        Self.removeTemporaryPDFs()
    }

    /// PDFs handed to another app are copied to a temporary folder first. Nothing else removes
    /// them, and one from a private window must not outlive the session.
    static func removeTemporaryPDFs() {
        try? FileManager.default.removeItem(
            at: FileManager.default.temporaryDirectory.appendingPathComponent("NookPDFs", isDirectory: true))
    }

    // MARK: - External URL Handling

    /// Handles URL events from AppleScript/AppleEvents
    @objc private func handleGetURLEvent(
        _ event: NSAppleEventDescriptor, withReplyEvent replyEvent: NSAppleEventDescriptor
    ) {
        guard let stringValue = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
            let url = URL(string: stringValue)
        else {
            return
        }

        // nook:// commands come only through this event, and never from Nook itself.
        if url.scheme?.lowercased() == NookURLCommand.scheme {
            let sender = event.attributeDescriptor(forKeyword: AEKeyword(keySenderPIDAttr))?.int32Value
            guard sender != getpid() else {
                AppDelegate.log.info("Ignored a command link Semperine sent itself")
                return
            }
            handleIncoming(url: url)
            return
        }

        // Security: Only allow http/https URLs from external automation
        guard let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return
        }

        handleIncoming(url: url)
    }

    /// Routes incoming external URLs to the browser manager
    ///
    /// If the browser manager isn't ready yet (cold launch via URL click),
    /// queues the URL and drains it once `browserManager` is set.
    /// Debug only: the start address opens in a private window (`-NookStartPrivate`).
    private var startsPrivate = false

    private func handleIncoming(url: URL) {
        guard let manager = browserManager else {
            AppDelegate.log.info("Queuing URL for deferred open: \(url.host ?? "", privacy: .private(mask: .hash))")
            pendingURLs.append(url)
            return
        }
        Task { @MainActor in
            if startsPrivate, let window = manager.createIncognitoWindow() {
                startsPrivate = false
                window.isSidebarVisible = true
                manager.tabs.open(url: url, in: window, placement: .newTab)
                return
            }
            if url.scheme?.lowercased() == NookURLCommand.scheme {
                manager.handleNookURL(url)
            } else {
                manager.presentExternalURL(url)
            }
        }
    }

    /// Opens any URLs that arrived before browserManager was available
    func drainPendingURLs() {
        guard !pendingURLs.isEmpty else { return }
        let urls = pendingURLs
        pendingURLs.removeAll()
        urls.forEach { handleIncoming(url: $0) }
    }
}
