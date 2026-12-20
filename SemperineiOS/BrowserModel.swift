// Licensed under GPL-3.0. See LICENSE.
//
//  BrowserModel.swift
//  NookiOS
//
//  The iOS stand-in for BrowserManager: owns the managers, one window state, and the
//  conformances the packages need (BrowserModel+Seams.swift). One scene, one WKWebView
//  per session, no extensions (they are the Mac's).
//

import Combine
import OSLog
import SwiftData
import SwiftUI
import WebKit
import NookBlocker
import NookDesign
import NookSettings
import NookSync
import NookWeb

@MainActor
final class BrowserModel: ObservableObject {
    let settings: NookSettingsService
    let windowRegistry = WindowRegistry()
    let blocker: ContentBlockerManager
    let tabs: TabsController
    /// The saved tabs.
    let regularWindow = BrowserWindowState()
    /// The private tabs while they are open: a tree of their own and a data store that is
    /// never written to disk. Nil until private browsing is first opened.
    @Published private(set) var privateWindow: BrowserWindowState?
    /// True while the private tabs are the ones in front.
    @Published private(set) var isPrivate = false
    /// The window the chrome shows.
    var window: BrowserWindowState { (isPrivate ? privateWindow : nil) ?? regularWindow }
    /// The private tabs have been left and want Face ID or the passcode to be seen again.
    @Published var privateLocked = false
    /// When the app last left the screen with private tabs open, for their time limit.
    var privateLeftAt: Date?
    /// A few words shown under the status bar for a moment.
    @Published var notice: String?
    private var noticeTask: Task<Void, Never>?
    /// True while the find bar stands in for the address bar.
    @Published var isFinding = false
    /// The tab overview: every open tab as a card, over the page.
    @Published var showsSwitcher = false
    /// Which way the pages are moving when a swipe on the bar changes tab: 1 brings the new
    /// page in from the trailing edge, -1 from the leading. Read once, as the page changes.
    var pageSlide: (direction: CGFloat, at: Date)?

    /// How far to one side of the middle the card being opened sits in the tab view, so the
    /// page grows out of that card and not out of the middle one.
    @Published var cardDrift: CGFloat = 0
    /// The tab view has settled over the page: the page is out of sight and its card shows
    /// its picture. Until then the card is left empty and the page itself is the picture,
    /// so there are never two of it on the way in or out.
    @Published var pageTucked = false

    /// Something asked of the bar's address field from outside it.
    @Published var radialPick: RadialItem?
    /// The Menu should come up with the page's tools already open.
    var opensPageTools = false

    /// How the page maps onto its card in the tab view: the scale, and the point that stays
    /// put, as a share of the whole screen and of the tab view's own bounds. Measured from
    /// the card itself and kept between launches, so page and card move as one picture.
    @Published var cardZoom = CardZoom.saved {
        didSet { if cardZoom != oldValue { cardZoom.save() } }
    }

    struct CardZoom: Equatable {
        var scale: CGFloat = 0.72
        var pageAnchorY: CGFloat = 0.53
        var switcherAnchorY: CGFloat = 0.53
        /// How much of the page's height its card shows, from the top: the rest is cut off
        /// under the card, so the page behind does not hang out below it.
        var shown: CGFloat = 0.9

        private static let key = "phone.cardZoom"

        static var saved: CardZoom {
            guard let v = UserDefaults.standard.array(forKey: key) as? [Double], v.count >= 3,
                  v[0] > 0.4, v[0] < 0.95 else { return CardZoom() }
            var zoom = CardZoom(scale: v[0], pageAnchorY: v[1], switcherAnchorY: v[2])
            if v.count > 3, v[3] > 0.3, v[3] <= 1 { zoom.shown = v[3] }
            return zoom
        }

        func save() {
            UserDefaults.standard.set([Double(scale), Double(pageAnchorY), Double(switcherAnchorY), Double(shown)], forKey: Self.key)
        }
    }
    /// Set to start typing for a new tab; the bar takes it and clears it.
    @Published var wantsCompose = false
    /// The active space's data store; PageSession waits on the publisher when this is nil.
    @Published var currentProfileValue: Profile?

    // MARK: - Chrome

    @Published var sheet: ChromeSheet?
    @Published var dialog: ChromeDialog?
    /// Live downloads, held only because WKDownload.delegate is weak.
    var downloads: [IOSDownload] = []
    /// Owns the history store for as long as the app runs.
    private var history: ModelContainer?
    private var memory: MemoryPressureWatcher?
    private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Nook", category: "BrowserModel")
    /// The app's one model, for what the system asks of the app from outside its views:
    /// App Shortcuts, Siri, Spotlight and the Action button.
    static weak var shared: BrowserModel?

    init() {
        let settings = NookSettingsService()
        self.settings = settings
        let blocker = ContentBlockerManager(settings: settings)
        self.blocker = blocker
        self.tabs = TabsController(
            settings: settings, windowRegistry: windowRegistry, blocker: blocker)

        // History feeds the address field's suggestions and the History page. On this device
        // only, as on the Mac: the default configuration took the app's iCloud container and
        // asked CloudKit to sync it, which refused the model (no defaults, a unique id), so
        // the store never opened and the phone kept no history (found 2026-12-15).
        let historyStore = ModelConfiguration(cloudKitDatabase: .none)
        if let container = try? ModelContainer(for: HistoryEntity.self, configurations: historyStore) {
            self.history = container
            tabs.history = HistoryManager(context: container.mainContext)
        }

        tabs.webViews = self
        tabs.sessionDelegate = self
        tabs.alerts = self
        blocker.attach(host: self)

        windowRegistry.register(window)
        windowRegistry.setActive(window)
        tabs.attach(window: window)
        currentProfileValue = window.spaceID.flatMap { tabs.profile(forSpace: $0) }

        // iCloud sync, off until turned on in Settings. Every build of this target carries the
        // iCloud entitlement, and CloudKit is not touched before the engine starts.
        if !tabs.isReadOnly {
            let engine = CloudSyncEngine(
                directory: TabsController.defaultDirectory.deletingLastPathComponent()
                    .appendingPathComponent("Sync", isDirectory: true),
                containerID: SyncContainer.id,
                deviceID: settings.syncDeviceID,
                deviceName: UIDevice.current.name
            )
            tabs.attachSyncEngine(engine)
            if settings.syncEnabled { engine.start() }
        }

        // Ad blocking is a core feature on the phone: on unless the user has turned it off.
        // The settings service registers false as the default, so only the persisted domain
        // says whether the user ever chose.
        let persisted = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")
        if persisted?["settings.adBlockerEnabled"] == nil {
            settings.adBlockerEnabled = true
        }
        // The phone has no screen for these two, so they are simply on everywhere: fingerprinting
        // protection and tracking parameters stripped from links, private or not.
        if !UserDefaults.standard.bool(forKey: "ios.protectionEverywhere") {
            settings.enhancedFingerprintingProtection = .allWindows
            settings.removeTrackingFromLinks = .allWindows
            UserDefaults.standard.set(true, forKey: "ios.protectionEverywhere")
        }
        blocker.setEnabled(settings.adBlockerEnabled)
        blocker.prepareLinkCleaning()
        CardPictures.start()
        // Private tabs never survive a launch, so neither do their downloads.
        IOSDownload.clearPrivateDownloads()
        Self.shared = self
        log.notice("Model ready: \(self.tabs.orderedSpaces.count) spaces, selected \(String(describing: self.window.selectedItemID), privacy: .public)")
    }

    /// Loads the window's selected page once the blocker has had up to two seconds to activate,
    /// the same wait BrowserManager.applyStartupLoadMode makes on macOS.
    func start() async {
        if !blocker.isEnabled, let activation = blocker.activationTask {
            await withTaskGroup(of: Void.self) { group in
                group.addTask { await activation.value }
                group.addTask { try? await Task.sleep(for: .seconds(2)) }
                await group.next()
                group.cancelAll()
            }
        }
        if let selected = window.selectedItemID {
            tabs.select(selected, in: window)
        }
        memory = MemoryPressureWatcher(tabs: tabs) { [weak self] in
            guard let self else { return [] }
            return self.tabs.recentItems(in: self.window)
        }
        #if DEBUG
        // Hands-off checks: `xcrun simctl launch <udid> com.gstudios.nook -NookStartURL <url>`.
        // Always in a tab of its own: `navigate` loads into the selected tab, which is one of the
        // owner's real synced tabs (it did exactly that until 2026-12-08).
        if let start = UserDefaults.standard.string(forKey: "NookStartURL") {
            // `-NookStartPrivate YES` opens it in a private tab instead, for checking private chrome.
            if UserDefaults.standard.bool(forKey: "NookStartPrivate") {
                showPrivate()
                privateLocked = false
            }
            openInNewTab(start)
        }
        // `-NookStartShared <url>` opens it as a link from another app, into Shared with You.
        if let shared = UserDefaults.standard.string(forKey: "NookStartShared"), let url = URL(string: shared) {
            openShared(url)
        }
        // After the startup warm-up, so there is something to unload.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(8))
            MemoryPressureWatcher.simulateWarningIfRequested()
        }
        #endif
        objectWillChange.send()
    }

    var selectedSession: PageSession? { tabs.selectedSession(in: window) }

    /// Shows `text` under the status bar for a couple of seconds.
    func flash(_ text: String) {
        noticeTask?.cancel()
        notice = text
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.4))
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }

    /// Opens the tab gallery, with a fresh picture of the page in front.
    func showSwitcher() {
        isFinding = false
        // Already there, the page is small behind its card: no picture to take.
        if !showsSwitcher { selectedSession?.captureSwitcherSnapshot() }
        showsSwitcher = true
    }

    /// The open tabs as a list, in a card over the page: a swipe up on the bar. Locked private tabs show there blurred, under Unlock.
    /// The deck is set aside for now (2026-12-07); `showSwitcher` still opens it.
    func showTabList() {
        isFinding = false
        if showsSwitcher { hideSwitcher() }
        raiseCurrentTab()
        sheet = .list
    }

    /// The tab in front goes first among the tabs as the list opens, so it is always in the
    /// same place (owner, 2026-12-19: "when you are on the active tab, it becomes the highest
    /// one on the list"). Bookmarks and shared tabs keep their places; this phone's tab order
    /// never syncs. Done before the list shows, with no animation, so nothing moves in sight.
    private func raiseCurrentTab() {
        guard let spaceID = window.spaceID,
              let current = tabs.selectedItemID(in: window),
              tabs.item(current)?.parent == .tabs(spaceID: spaceID),
              tabs.children(of: .tabs(spaceID: spaceID)).first?.id != current else { return }
        var instant = Transaction(); instant.disablesAnimations = true
        withTransaction(instant) { tabs.move(current, to: .tabs(spaceID: spaceID), after: nil) }
    }

    // MARK: - From outside the app

    /// A link from another app or a Handoff from another device: a new tab among the saved
    /// ones, in front, whatever was up.
    func openFromOutside(_ url: URL) {
        sheet = nil
        isFinding = false
        if showsSwitcher { hideSwitcher() }
        if isPrivate { showRegular() }
        openInNewTab(url.absoluteString)
    }

    /// A link from another app (Messages, Mail, Maps…): as `openFromOutside`, but the tab goes
    /// into Shared with You at the end of the list (owner, 2026-12-15). Handoff and the app's
    /// own links are not shared links and stay with `openFromOutside`.
    func openShared(_ url: URL) {
        sheet = nil
        isFinding = false
        if showsSwitcher { hideSwitcher() }
        if isPrivate { showRegular() }
        tabs.openShared(url: url, in: window)
        objectWillChange.send()
    }

    /// New Tab or New Private Tab from Shortcuts, Siri, Spotlight or the Action button: the
    /// panel comes up empty, ready to type. Locked private tabs show their Unlock button first.
    func startNewTab(private wantsPrivate: Bool) {
        sheet = nil
        isFinding = false
        if wantsPrivate {
            showPrivate()
            if privateLocked {
                sheet = .list
                return
            }
        } else if isPrivate {
            showRegular()
        }
        if showsSwitcher { hideSwitcher() }
        wantsCompose = true
    }

    // MARK: - Private browsing

    /// Into the private tabs. The first time, the gallery shows an empty private deck and
    /// the plus starts the first private tab; nothing is opened on its own.
    func showPrivate() {
        guard !isPrivate else { return }
        isFinding = false
        let state = privateWindow ?? makePrivateWindow()
        privateWindow = state
        isPrivate = true
        windowRegistry.setActive(state)
        // Private pages are always blocked, whatever the setting says.
        if !blocker.isEnabled { blocker.setEnabled(true) }
    }

    /// Back to the saved tabs. The private ones stay as they were, behind the lock, until
    /// they are closed or their time runs out.
    func showRegular() {
        guard isPrivate else { return }
        isFinding = false
        // Left, the private tabs lock at once: coming back to them asks for Face ID.
        if Self.privateLocks, let privateWindow, !tabs.openOrder(in: privateWindow).isEmpty {
            privateLocked = true
        }
        isPrivate = false
        windowRegistry.setActive(regularWindow)
        if let selected = regularWindow.selectedItemID {
            tabs.select(selected, in: regularWindow)
        }
    }

    private func makePrivateWindow() -> BrowserWindowState {
        let state = BrowserWindowState()
        state.isIncognito = true
        state.ephemeralProfile = Profile.createEphemeral()
        windowRegistry.register(state)
        tabs.attach(window: state)
        log.notice("Private browsing started")
        return state
    }

    /// Ends private browsing: every private page closes and its data store is destroyed.
    func closePrivate() {
        guard let state = privateWindow else { return }
        showRegular()
        privateWindow = nil
        tabs.detach(window: state)
        windowRegistry.unregister(state.id)
        let profile = state.ephemeralProfile
        state.ephemeralProfile = nil
        state.spaceID = nil
        profile?.destroyEphemeralDataStore()
        IOSDownload.clearPrivateDownloads()
        privateLocked = false
        privateLeftAt = nil
        if !settings.adBlockerEnabled { blocker.setEnabled(false) }
        flash("Private tabs closed.")
        log.notice("Private browsing ended")
    }

    /// Back from the gallery to the page in front. The page takes its card's place before
    /// anything moves, then grows out of it.
    func hideSwitcher() {
        guard showsSwitcher else { return }
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { pageTucked = false }
        withAnimation(NookDesign.Motion.bouncy) { showsSwitcher = false }
    }

    /// What the plus does with what was typed: a new tab, unless the one in front is still blank.
    func openInNewTab(_ input: String) {
        if let session = selectedSession, session.url == TabsController.homeURL {
            session.navigate(to: input)
        } else if let url = URL(string: normalizeURL(input, queryTemplate: settings.resolvedSearchEngineTemplate)) {
            tabs.open(url: url, in: window, placement: .newTab)
            objectWillChange.send()
        }
    }

    func navigate(_ input: String) {
        if let session = selectedSession {
            session.navigate(to: input)
        } else if let url = URL(string: normalizeURL(input, queryTemplate: settings.resolvedSearchEngineTemplate)) {
            tabs.open(url: url, in: window, placement: .newTab)
            objectWillChange.send()
        }
    }
}
