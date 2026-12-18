// Licensed under GPL-3.0. See LICENSE.
//
//  PageSession.swift
//  Nook
//
//  One live page for one item. Holds the web view, committed URL, title, favicon, loading,
//  navigation and media state. The item itself (parent, order, home URL) lives in TabTree;
//  the session reports committed URLs and titles to its TabsController.
//

import Combine
import NookBlocker
import NookTabsCore
import NookSettings
import OSLog
import SwiftUI
import Translation
import WebKit

@MainActor
@Observable
public final class PageSession: NSObject, Identifiable {
    // MARK: - Identity

    public let itemID: UUID
    public var id: UUID { itemID }
    @ObservationIgnored static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Nook", category: "PageSession")
    /// A session in a private window: ephemeral profile, never saved, no extensions.
    public let isPrivate: Bool

    @ObservationIgnored public weak var controller: TabsController?

    /// The profile whose data store this page uses.
    public var profile: Profile? {
        detachedProfile ?? controller?.profile(for: self)
    }

    // MARK: - Detached Pages

    /// Set while the page is shown outside the tab tree, in Peek or a mini window: the data store
    /// it uses and the window it belongs to. Cleared when the page becomes a tab.
    @ObservationIgnored public internal(set) var detachedProfile: Profile?
    @ObservationIgnored public internal(set) weak var detachedWindow: BrowserWindowState?
    /// The tab whose page opened this popup, so a guarded one passes its guard on when the popup becomes a tab.
    @ObservationIgnored var popupOpenerID: UUID?
    /// The site that opened this popup. Until the popup commits a page of its own, the opener can
    /// write anything into it, so this is the origin a window shows for it.
    @ObservationIgnored public internal(set) var popupOpenerHost: String?
    /// Location answers given on the page now loaded, by origin, so a page that keeps asking is
    /// not a page that keeps prompting. Emptied when the page is replaced.
    @ObservationIgnored var locationAnswersThisPage: [String: Bool] = [:]
    /// Runs when the page calls `window.close()`, so Peek or the mini window can close.
    @ObservationIgnored public var onClose: (() -> Void)?
    /// True for a page another page opened as a new window, until Semperine loads an address
    /// in it itself. Only such a tab may close with `window.close()`: never one the person
    /// opened, and no longer one they have since taken somewhere of their own choosing.
    @ObservationIgnored var openedByScript = false
    /// Asked about each main-frame address before it loads. True ends the navigation there:
    /// an extension's sign-in flow stops at its redirect address, which is never loaded.
    @ObservationIgnored public var navigationInterceptor: ((URL) -> Bool)?
    public var isDetached: Bool { detachedProfile != nil }
    /// A background reader page for Look It Up: quiet in every way an agent page is, and it
    /// opens no popup and starts no download.
    @ObservationIgnored public internal(set) var isQuiet = false
    /// Asked before a quiet page loads an http(s) address in any frame; false stops the load.
    @ObservationIgnored var navigationGate: (@Sendable (URL) async -> Bool)?
    /// The address the gate just passed, so its second trip through the policy check goes on.
    @ObservationIgnored var gatePassedURL: URL?
    /// Rules a reader page's view gets before it loads anything: nothing on this network.
    @ObservationIgnored var readerRules: WKContentRuleList?

    // MARK: - Page State

    /// Last committed URL (or the URL being loaded when nothing has committed yet).
    public var url: URL
    public var title: String
    public var favicon: SwiftUI.Image
    /// A page the ad blocker stopped from loading. The blocked-page card shows while it is set.
    public internal(set) var blockedURL: URL?
    /// A main-frame load that failed before committing. The error page shows while it is set,
    /// and the page under it neither plays nor starts playing until it goes.
    public internal(set) var loadError: PageLoadError? {
        didSet {
            guard (loadError == nil) != (oldValue == nil) else { return }
            primaryWebView?.setAllMediaPlaybackSuspended(loadError != nil, completionHandler: nil)
        }
    }
    /// Set while the error page shows when Nook starts a navigation (address bar, Back, Reload, Try
    /// Again); the next provisional start takes it. Only such a start dismisses the error page, not
    /// a load the page under it begins.
    @ObservationIgnored var nookBeganNavigation = false

    /// Called after Nook starts a navigation in one of this page's views.
    public func nookStartedNavigation() { nookBeganNavigation = loadError != nil }
    /// The site enhanced fingerprinting protection is off for until the tab leaves it.
    var enhancedFingerprintingProtectionOffHost: String?

    public enum LoadingState: Equatable {
        case idle
        case didStartProvisionalNavigation
        case didCommit
        case didFinish
        case didFail(Error)
        case didFailProvisionalNavigation(Error)

        public static func == (lhs: LoadingState, rhs: LoadingState) -> Bool {
            switch (lhs, rhs) {
            case (.idle, .idle),
                (.didStartProvisionalNavigation, .didStartProvisionalNavigation),
                (.didCommit, .didCommit),
                (.didFinish, .didFinish):
                return true
            case (.didFail, .didFail),
                (.didFailProvisionalNavigation, .didFailProvisionalNavigation):
                return lhs.description == rhs.description
            default:
                return false
            }
        }

        public var isLoading: Bool {
            switch self {
            case .idle, .didFinish, .didFail, .didFailProvisionalNavigation:
                return false
            case .didStartProvisionalNavigation, .didCommit:
                return true
            }
        }

        var description: String {
            switch self {
            case .idle:
                return "Idle"
            case .didStartProvisionalNavigation:
                return "Loading started"
            case .didCommit:
                return "Content loading"
            case .didFinish:
                return "Loading finished"
            case .didFail(let error):
                return "Loading failed: \(error.localizedDescription)"
            case .didFailProvisionalNavigation(let error):
                return "Connection failed: \(error.localizedDescription)"
            }
        }
    }

    public var loadingState: LoadingState = .idle
    public var isLoading: Bool { loadingState.isLoading }
    public var canGoBack: Bool = false
    public var canGoForward: Bool = false
    /// WebKit's own PDF viewer is showing the page, so Nook draws its controls over it.
    public var isDisplayingPDF: Bool = false
    /// A small picture of the page taken as the window left it, for the Control-Tab switcher.
    public var switcherSnapshot: PlatformImage?
    /// The link under the pointer while Shift is held, for Link Previews; nil otherwise.
    public var linkPreview: LinkPreviewTarget?
    /// True while Reader is drawn over the page.
    public var isReaderShown = false
    /// The phone's Request Desktop Site: the next loads ask for the desktop page. Unused on macOS.
    public var prefersDesktopSite = false
    /// Bumped whenever the PDF controls should show: a PDF loads, or the pointer moves over one.
    public private(set) var pdfControlsReveal = 0
    @ObservationIgnored private var lastPDFControlsReveal: ContinuousClock.Instant?

    /// Called on every mouse move over the page. Cheap on an ordinary page, and on a PDF it
    /// publishes at most four times a second, since each publish redraws the controls.
    public func pointerMovedOverPage() {
        guard isDisplayingPDF else { return }
        let now = ContinuousClock.now
        if let last = lastPDFControlsReveal, now - last < .milliseconds(250) { return }
        lastPDFControlsReveal = now
        pdfControlsReveal &+= 1
    }

    /// After a load: a reload keeps the controls' view, so without this they stayed hidden.
    func pdfLoadStateChanged(_ webView: WKWebView) {
        isDisplayingPDF = webView.nookIsDisplayingPDF
        if isDisplayingPDF { pdfControlsReveal &+= 1 }
    }

    // MARK: - Translation

    /// The page's text is shown translated, or a translation is under way.
    public internal(set) var isTranslated = false
    /// How far the current pass of translation has got, 0 to 1. Nil when nothing is in flight.
    public internal(set) var translationProgress: Double?
    @ObservationIgnored var translationPassDone = 0
    @ObservationIgnored var translationPassTotal = 0
    /// The detected language while the window offers to translate the page.
    public internal(set) var translationOffer: Locale.Language?
    /// Requests a view-hosted session for language downloads, or any translation on Sequoia.
    public internal(set) var translationRequest: TranslationSession.Configuration?
    /// True while only the page's text in another script is being translated.
    @ObservationIgnored var translationForeignOnly = false
    @ObservationIgnored var translationSource: Locale.Language?
    @ObservationIgnored var translationGeneration = 0
    @ObservationIgnored var translationFeed: AsyncStream<[[String: Any]]>.Continuation?
    @ObservationIgnored var installedTranslation: Task<Void, Never>?

    // MARK: - Web Process Crash Tracking

    public var webProcessCrashCount: Int = 0
    public var lastWebProcessCrashDate: Date = .distantPast

    /// The last page whose text went to history search, so a re-commit does not read it again.
    @ObservationIgnored var lastTextCapture: (url: URL, at: Date)?

    // MARK: - Media State

    public var hasPlayingVideo: Bool = false
    public var hasVideoContent: Bool = false
    public var hasPiPActive: Bool = false
    public var hasPlayingAudio: Bool = false
    public var isAudioMuted: Bool = false
    public var hasAudioContent: Bool = false {
        didSet {
            if oldValue != hasAudioContent {
                if hasAudioContent {
                    startNativeAudioMonitoring()
                } else {
                    stopNativeAudioMonitoring()
                }
            }
        }
    }

    // MARK: - Chrome

    public var pageBackgroundColor: PlatformColor? = nil
    public var topBarBackgroundColor: PlatformColor? = nil
    /// Option key state for Peek on link click.
    @ObservationIgnored public var isOptionKeyDown: Bool = false
    @ObservationIgnored public var onLinkHover: ((String?) -> Void)? = nil
    /// The link under the pointer, as the page last reported it: what a three-finger tap opens.
    @ObservationIgnored public internal(set) var hoveredLinkURL: URL?
    @ObservationIgnored public var onCommandHover: ((String?) -> Void)? = nil
    @ObservationIgnored public var pendingContextMenuPayload: WebContextMenuPayload?

    // MARK: - OAuth Flow State

    /// Whether this page hosts an OAuth/sign-in flow popup.
    public var isOAuthFlow: Bool = false
    /// The item whose page started this OAuth flow.
    @ObservationIgnored var oauthParentItemID: UUID?
    /// The OAuth provider host (e.g., "accounts.google.com") for tracking protection exemption.
    @ObservationIgnored var oauthProviderHost: String?

    // MARK: - Internal State

    /// Back and forward history kept across an unload, so the next view comes back with it.
    @ObservationIgnored var savedHistory: Any?
    /// Counts back and forward swipes, so a late snapshot cleanup never touches a newer swipe.
    @ObservationIgnored var navigationGestureCount = 0
    /// One-shot initial-navigation suppression for a WebKit-created popup.
    @ObservationIgnored var isPopupHost: Bool = false
    /// The extension whose pages this view was built to show (`scheme://host`), nil for a web view.
    @ObservationIgnored public internal(set) var viewExtensionOrigin: String?
    @ObservationIgnored private var isReplacingView = false
    /// JavaScript dialogs since the last commit, and whether the user silenced the page.
    @ObservationIgnored var jsDialogCount = 0
    @ObservationIgnored var jsDialogsSuppressed = false
    /// When the person last answered "Leave this page?" with Stay, so a page that reloads itself
    /// in a loop is not asked about again and again. Cleared when a page commits.
    @ObservationIgnored var stayedOnPageAt: Date?
    /// The close the person asked for, held while the page is asked about its unsaved work. It
    /// runs once WebKit reports the page may close. Dropped by Stay and by a commit.
    @ObservationIgnored var closeAskedByPerson: (() -> Void)?
    /// Counts the web process going quiet and answering again, so a late check for an
    /// unresponsive page never acts on a newer state.
    @ObservationIgnored var responsivenessChanges = 0
    /// Set when Semperine ends an unresponsive page's process itself, so the termination that
    /// follows reloads the page at once and is not counted as a crash.
    @ObservationIgnored var endedUnresponsiveProcess = false
    /// An open-in-another-app sheet is up, so a redirect loop cannot stack more.
    @ObservationIgnored var externalAppConfirmPending = false
    /// URL rewrites since the last commit; capped so a server redirecting back cannot loop us.
    @ObservationIgnored var navigationRewrites = 0
    /// Downloads since the last commit, the person's answer about more of them, and the answers
    /// waiting on that question. Requests made inside a click are remembered until their response.
    @ObservationIgnored var downloadsThisPage = 0
    @ObservationIgnored var downloadAnswerHost: String?
    /// Holds WebKit's find delegate, which the web view keeps only weakly.
    @ObservationIgnored var findBridge: PageFindBridge?
    @ObservationIgnored var moreDownloadsAllowed: Bool?
    @ObservationIgnored var downloadDecisionsWaiting: [(Bool) -> Void] = []
    @ObservationIgnored var clickedRequestURLs: [URL] = []
    /// The page's main response said `Cache-Control: no-store`, so its text stays out of history.
    @ObservationIgnored var pageAskedNotToStore = false
    /// The main page's response, in memory only, for Ura (Mac, Shift-Command-U), which names
    /// the host and CDN from its headers. Header names are lowercased.
    @ObservationIgnored public internal(set) var mainResponse: (url: String, status: Int, headers: [String: String])?
    @ObservationIgnored var hasFavicon: Bool = false
    @ObservationIgnored var faviconFetchInFlight: Bool = false
    @ObservationIgnored var faviconFetchKey: String?
    @ObservationIgnored var faviconFetchAttempts: Int = 0
    static let maxFaviconRetries = 3

    @ObservationIgnored var lastSampledDomain: String? = nil
    @ObservationIgnored var lastTopBarDomain: String? = nil
    @ObservationIgnored var pendingThemeColorUpdate: DispatchWorkItem? = nil

    @ObservationIgnored var audioDeviceListenerProc: AudioDeviceListenerProc?
    @ObservationIgnored var audioListenerHelper: AudioListenerHelper?
    @ObservationIgnored var isMonitoringNativeAudio = false
    @ObservationIgnored var hasAddedCoreAudioListener = false
    /// AudioDeviceID the "is running somewhere" listener is currently attached to.
    /// UInt32 rather than AudioDeviceID so this file stays free of a macOS-only type.
    @ObservationIgnored var audioRunningListenerDevice: UInt32?
    @ObservationIgnored var profileAwaitCancellable: AnyCancellable?
    @ObservationIgnored var webStoreHandler: AnyObject?
    @ObservationIgnored var didNotifyOpenToExtensions: Bool = false

    @ObservationIgnored let themeColorObservedWebViews = NSHashTable<AnyObject>.weakObjects()
    @ObservationIgnored let navigationStateObservedWebViews = NSHashTable<AnyObject>.weakObjects()

    // MARK: - Web View Ownership

    var primaryWebView: WKWebView?
    /// The window that owns the primary web view; nil until a window displays the page.
    @ObservationIgnored var primaryWindowId: UUID?

    public var isUnloaded: Bool { primaryWebView == nil }

    /// Console and network log while Developer Mode is on; nil otherwise.
    public internal(set) var devCapture: DevCapture?

    /// The existing web view. Never creates one.
    public var webView: WKWebView? { primaryWebView }

    /// Ends the suspended pages WebKit keeps for instant Back and Forward, each a whole
    /// WebContent process. History stays; Back loads the page again.
    public func clearPageCache() { primaryWebView?.nookClearBackForwardCache() }

    /// The web view, created on first access.
    public var activeWebView: WKWebView {
        if primaryWebView == nil {
            setupWebView()
        }
        return primaryWebView!
    }

    /// The web view only once a window displays it, so callers never create orphan views.
    public var assignedWebView: WKWebView? {
        primaryWindowId != nil ? primaryWebView : nil
    }

    // MARK: - Init

    public init(
        itemID: UUID,
        url: URL,
        title: String,
        isPrivate: Bool,
        controller: TabsController?
    ) {
        self.itemID = itemID
        self.url = url
        self.title = title
        self.isPrivate = isPrivate
        self.controller = controller
        self.favicon = SwiftUI.Image(systemName: "globe")
        super.init()
        restoreFaviconFromCache()
    }

    deinit {
        profileAwaitCancellable?.cancel()
        themeColorObservedWebViews.removeAllObjects()
    }

    // MARK: - Web View Lifecycle

    public func loadWebViewIfNeeded() {
        if primaryWebView == nil {
            setupWebView()
        }
        ensureFaviconLoaded()
    }

    /// Makes `webView` the primary view, owned by the window that displays it first.
    public func assignWebView(_ webView: WKWebView, toWindow windowId: UUID) {
        primaryWebView = webView
        primaryWindowId = windowId
    }

    private func setupWebView() {
        let interval = BrowserPerformance.signposter.beginInterval("WebViewCreation")
        defer { BrowserPerformance.signposter.endInterval("WebViewCreation", interval) }
        let resolvedProfile = profile
        let configuration: WKWebViewConfiguration
        if let ownersConfiguration = extensionConfiguration(for: url) {
            // Handlers are keyed by name, so the view gets a controller of its own. Nook's page
            // scripts and rule lists are for web pages and stay off an extension's.
            ownersConfiguration.userContentController = WKUserContentController()
            configuration = ownersConfiguration
            viewExtensionOrigin = Self.extensionOrigin(of: url)
        } else if let resolvedProfile {
            configuration = BrowserConfiguration.shared.webViewConfiguration(
                for: resolvedProfile, base: controller?.tabEvents?.baseConfiguration(for: self))
        } else {
            // Edge case: no profile yet. Delay creating WKWebView until one resolves.
            if profileAwaitCancellable == nil {
                profileAwaitCancellable = controller?.sessionDelegate?
                    .currentProfilePublisher
                    .receive(on: RunLoop.main)
                    .sink { [weak self] value in
                        guard let self else { return }
                        if value != nil && self.primaryWebView == nil {
                            self.profileAwaitCancellable?.cancel()
                            self.profileAwaitCancellable = nil
                            self.setupWebView()
                            if self.primaryWebView != nil {
                                for (_, windowState) in self.controller?.windowRegistry.windows ?? [:] {
                                    windowState.refreshCompositor()
                                }
                            }
                        }
                    }
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                    self?.profileAwaitCancellable?.cancel()
                    self?.profileAwaitCancellable = nil
                }
            }
            return
        }

        // Agent pages never get the extension controller: extensions could open windows and
        // activate the app from an Agent page.
        if isAgentPage {
            configuration.webExtensionController = nil
        } else if configuration.webExtensionController == nil,
                  let extensionController = controller?.tabEvents?.nativeController(for: self) {
            configuration.webExtensionController = extensionController
        }

        // An agent page cannot take the person's screen for element full screen. Its own copy of
        // the preferences, so other pages keep full screen.
        if isAgentPage, let preferences = configuration.preferences.copy() as? WKPreferences {
            preferences.isElementFullscreenEnabled = false
            configuration.preferences = preferences
        }
        let created = controller?.webViews?.makeWebView(configuration: configuration)
        (created as? SessionWebView)?.contextMenuBridge = WebContextMenuBridge(session: self, configuration: configuration)
        primaryWebView = created

        guard let webView = primaryWebView else {
            Self.log.error("No web view created for item \(self.itemID.uuidString, privacy: .public)")
            return
        }
        (webView as? SessionWebView)?.owningSession = self
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        setupThemeColorObserver(for: webView)
        setupNavigationStateObservers(for: webView)
        configure(webView)
        if isQuiet {
            // Nobody sees or hears a reader page: no sound, no playback, no request to this network.
            webView.isMuted = true
            webView.setAllMediaPlaybackSuspended(true, completionHandler: nil)
            if let readerRules { webView.configuration.userContentController.add(readerRules) }
        }

        // Inform extensions before loading so content scripts and messaging can resolve this
        // page during early document phases.
        if !didNotifyOpenToExtensions {
            controller?.tabEvents?.tabOpened(self)
            if controller?.activeWindowSession === self {
                controller?.tabEvents?.tabActivated(new: self, previous: nil)
            }
            didNotifyOpenToExtensions = true
        }
        // Consume popup suppression only after setup succeeds. WebKit drives the original
        // navigation; any replacement view must load the saved URL.
        let shouldLoadInitialURL = !isPopupHost
        isPopupHost = false
        let history = savedHistory
        savedHistory = nil
        if shouldLoadInitialURL, let history {
            webView.interactionState = history
            // Restoring shows the cached copy, as Back does; reload revalidates it like a fresh load.
            if webView.reload() == nil { load(url) }
        } else if shouldLoadInitialURL {
            load(url)
        }
    }

    /// `scheme://host` of an extension page's URL, nil for any other URL.
    public static func extensionOrigin(of url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), scheme == "webkit-extension" || scheme == "safari-web-extension",
              let host = url.host?.lowercased(), !host.isEmpty
        else { return nil }
        return scheme + "://" + host
    }

    /// The configuration of the loaded extension that owns `url`. WebKit serves an extension's
    /// page only to a view built from it. Private, Agent, Peek and mini window pages get none.
    private func extensionConfiguration(for url: URL) -> WKWebViewConfiguration? {
        guard Self.extensionOrigin(of: url) != nil, !isPrivate, !isAgentPage, !isDetached else { return nil }
        return controller?.tabEvents?.nativeController(for: self)?.extensionContext(for: url)?.webViewConfiguration
    }

    /// Drops the view and loads `newURL` in a new one. Back and forward history does not carry over.
    private func replaceView(toLoad newURL: URL) {
        isReplacingView = true
        defer { isReplacingView = false }
        unload()
        savedHistory = nil
        url = newURL
        loadWebViewIfNeeded()
        controller?.refreshWindows(showing: itemID)
    }

    /// Handlers, user agent and preferences shared by primary, clone and popup views.
    /// The view's controller must belong to this view alone: handlers are keyed by name.
    public func configure(_ webView: WKWebView) {
        let controller = webView.configuration.userContentController
        for name in messageHandlerNames {
            controller.removeScriptMessageHandler(forName: name)
            controller.add(self, name: name)
        }
        for name in observerHandlerNames {
            controller.removeScriptMessageHandler(forName: name, contentWorld: Self.observerWorld)
            controller.add(self, contentWorld: Self.observerWorld, name: name)
        }
        controller.removeScriptMessageHandler(forName: "pipStateChange", contentWorld: Self.pipStateWorld)
        controller.add(self, contentWorld: Self.pipStateWorld, name: "pipStateChange")
        for name in Self.linkHoverHandlerNames {
            controller.removeScriptMessageHandler(forName: name, contentWorld: Self.linkHoverWorld)
            controller.add(self, contentWorld: Self.linkHoverWorld, name: name)
        }
        controller.removeScriptMessageHandler(forName: Self.translateHandlerName, contentWorld: Self.translateWorld)
        controller.add(self, contentWorld: Self.translateWorld, name: Self.translateHandlerName)
        webView.customUserAgent = PlatformUserAgent.custom
        // Let the web content control its own background so extension styles (like Dark
        // Reader) can paint dark backgrounds. On the Mac nothing is painted until a page
        // commits, so a page still loading, a blank page or one whose process ended shows the
        // app's ground, not WebKit's neutral grey (owner, 2026-12-12: the page area looked like
        // another app). The commit turns it on (`webView(_:didCommit:)`).
        #if os(macOS)
        webView.setDrawsPageBackground(false)
        #else
        webView.setDrawsPageBackground(true)
        #endif
        if developerModeOn { attachDevCaptureHandler(to: webView) }
        webView.isInspectable = developerModeOn
        webView.allowsLinkPreview = true
        webView.configuration.preferences.isFraudulentWebsiteWarningEnabled = true
    }

    /// No document of its own to show: nothing loaded yet, or about:blank.
    static func isBlankPage(_ url: URL?) -> Bool {
        guard let url else { return true }
        return url.scheme == "about" && (url.absoluteString == "about:blank" || url.absoluteString.hasPrefix("about:blank#"))
    }

    /// Installs a WebKit-created popup view as this session's primary view. WebKit drives the
    /// popup's first navigation.
    func installPopupWebView(_ webView: WKWebView) {
        (webView as? SessionWebView)?.owningSession = self
        (webView as? SessionWebView)?.contextMenuBridge = WebContextMenuBridge(session: self, configuration: webView.configuration)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        primaryWebView = webView
        configure(webView)
        setupThemeColorObserver(for: webView)
        setupNavigationStateObservers(for: webView)
        if !didNotifyOpenToExtensions {
            controller?.tabEvents?.tabOpened(self)
            didNotifyOpenToExtensions = true
        }
    }

    /// Releases every web view for this page (primary and window clones) and resets
    /// live state. The item and its URL stay; selecting it again loads a fresh view.
    public func unload() {
        let interval = BrowserPerformance.signposter.beginInterval("TabEviction")
        defer { BrowserPerformance.signposter.endInterval("TabEviction", interval) }
        let primary = primaryWebView
        if let primary, primary.backForwardList.currentItem != nil {
            savedHistory = primary.interactionState
        }
        let coordinator = controller?.webViews
        let primaryIsPooled = primary.map { view in
            coordinator?.allWebViews(for: itemID).contains(where: { $0 === view }) == true
        } ?? false
        coordinator?.releaseWebViews(for: self)
        if let primary, !primaryIsPooled { cleanupClone(primary) }
        primaryWebView = nil
        // WebKit only supplies the original popup navigation. A replacement view must load the
        // saved URL through the normal setup path.
        isPopupHost = false
        viewExtensionOrigin = nil
        primaryWindowId = nil
        // The next view announces itself again (activation included).
        didNotifyOpenToExtensions = false
        stopNativeAudioMonitoring()
        profileAwaitCancellable?.cancel()
        profileAwaitCancellable = nil
        webStoreHandler = nil
        devCapture = nil
        resetTranslation()
        loadingState = .idle
        hasPiPActive = false
        hasPlayingVideo = false
        hasPlayingAudio = false
        hasAudioContent = false
        hasVideoContent = false
        // Also covers `tearDown`, which unloads first.
        switcherSnapshot = nil
    }

    /// Final cleanup when the page ends (item closed, pinned page closed, window closed).
    func tearDown() {
        hasPiPActive = false
        unload()
        savedHistory = nil
        isAudioMuted = false
        if webStoreHandler != nil {
            if let controller = primaryWebView?.configuration.userContentController {
                self.controller?.sessionDelegate?.removeWebStoreHandler(from: controller)
            }
            webStoreHandler = nil
        }
    }

    /// Detaches a view from this session: handlers, observers, delegates, superview.
    public func cleanupClone(_ webView: WKWebView) {
        webView.stopLoading()
        // Stop playback through WebKit; releasing the view tears down its document.
        webView.pauseAllMediaPlayback(completionHandler: nil)

        let controller = webView.configuration.userContentController
        for handlerName in messageHandlerNames {
            controller.removeScriptMessageHandler(forName: handlerName)
        }
        for name in observerHandlerNames {
            controller.removeScriptMessageHandler(forName: name, contentWorld: Self.observerWorld)
        }
        controller.removeScriptMessageHandler(forName: "pipStateChange", contentWorld: Self.pipStateWorld)
        for name in Self.linkHoverHandlerNames {
            controller.removeScriptMessageHandler(forName: name, contentWorld: Self.linkHoverWorld)
        }
        controller.removeScriptMessageHandler(forName: Self.translateHandlerName, contentWorld: Self.translateWorld)
        self.controller?.sessionDelegate?.removeWebStoreHandler(from: controller)
        detachDevCaptureHandler(from: webView)
        controller.removeScriptMessageHandler(
            forName: AdvancedRulesEngine.messageHandlerName, contentWorld: AdvancedRulesEngine.world)

        // Break the retain cycle WKWebView -> contextMenuBridge -> userContentController -> WKWebView.
        if let focusable = webView as? SessionWebView {
            focusable.contextMenuBridge?.detach()
            focusable.contextMenuBridge = nil
        }

        removeThemeColorObserver(from: webView)
        removeNavigationStateObservers(from: webView)
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.removeFromSuperview()
        self.controller?.webViews?.removeFromContainers(webView)
    }

    // MARK: - Navigation

    /// Loads a URL into a specific view. File URLs get read access to their directory so local
    /// subresources load. Uses the protocol cache policy: restoring an evicted page with
    /// returnCacheDataElseLoad served the stale cached document without revalidation.
    public static func loadPage(_ url: URL, in webView: WKWebView) {
        if url.isFileURL {
            // A file straight out of Downloads may be one a page put there. It reads itself only.
            let folder = url.deletingLastPathComponent()
            let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            let inDownloads = downloads.map { folder.standardizedFileURL.path == $0.standardizedFileURL.path } ?? false
            webView.loadFileURL(url, allowingReadAccessTo: inDownloads ? url : folder)
        } else {
            var request = URLRequest(url: url)
            request.timeoutInterval = 30.0
            webView.load(request)
        }
    }

    public func load(_ newURL: URL) {
        // Semperine, not a page, chose this address: the tab is the person's now.
        openedByScript = false
        // A view shows web pages or one extension's pages. Crossing over takes a new view.
        // A popup's view is WebKit's and stays as it is.
        if primaryWebView != nil, !isPopupHost, !isReplacingView {
            let wanted = extensionConfiguration(for: newURL) != nil ? Self.extensionOrigin(of: newURL) : nil
            if wanted != viewExtensionOrigin {
                replaceView(toLoad: newURL)
                return
            }
        }
        url = newURL
        // A new page on an unloaded session starts fresh instead of restoring, then leaving, the old one.
        savedHistory = nil
        loadingState = .didStartProvisionalNavigation

        // Grant extension access before loading so content scripts inject at document_start.
        controller?.tabEvents?.grantAccess(to: newURL, for: self)

        // Reset audio tracking for the new page; the mute preference is preserved.
        hasAudioContent = false
        hasPlayingAudio = false

        hasFavicon = false
        faviconFetchAttempts = 0

        PageSession.loadPage(newURL, in: activeWebView)

        // Keep other windows displaying this page on the same URL.
        controller?.sessionDelegate?.navigateAcrossWindows(itemID, to: newURL)

        Task { @MainActor in
            await fetchAndSetFavicon(for: newURL)
        }
    }

    /// Navigates to typed input with search engine normalization.
    public func navigate(to input: String) {
        let template = controller?.settings.resolvedSearchEngineTemplate ?? SearchProvider.google.queryTemplate
        guard let validURL = URL(string: normalizeURL(input, queryTemplate: template)) else { return }
        load(validURL)
    }

    /// Back in `view`, one window's view of this page (the primary by default). With no page left
    /// to go back to, the tab closes and the tab that opened it shows.
    public func goBack(in view: WKWebView? = nil) {
        // The failed page never entered WebKit's history: Back means the page under the error.
        if loadError != nil, hasCommittedPage {
            loadError = nil
            return
        }
        if let view = view ?? primaryWebView, view.canGoBack {
            view.goBack()
        } else if !canGoBack, let controller, let window = controller.window(for: self) {
            controller.returnToOpener(itemID, in: window)
        }
    }

    /// Whether Back does anything: history to go back through, or a tab to return to.
    public var canGoBackOrReturn: Bool { canGoBack || controller?.opener(of: itemID) != nil }

    public func goForward() {
        guard canGoForward else { return }
        primaryWebView?.goForward()
    }

    public func refresh() {
        if loadError != nil {
            retryFailedLoad()
            return
        }
        // An unloaded page has nothing to reload: recreate it, which loads the saved URL.
        guard primaryWebView != nil else {
            loadWebViewIfNeeded()
            controller?.refreshWindows(showing: itemID)
            return
        }
        loadingState = .didStartProvisionalNavigation
        // The primary view can also belong to the coordinator. Reload each view once.
        var views = controller?.webViews?.allWebViews(for: itemID) ?? []
        if let primary = primaryWebView { views.append(primary) }
        var reloaded = Set<ObjectIdentifier>()
        for view in views where reloaded.insert(ObjectIdentifier(view)).inserted {
            // reload() does nothing when no page ever committed (first load failed).
            if view.backForwardList.currentItem == nil || view.reload() == nil {
                PageSession.loadPage(url, in: view)
            }
        }
    }

    public func stop() {
        primaryWebView?.stopLoading()
        loadingState = .idle
    }

    /// Loads the page the ad blocker stopped, unblocked until this page moves to another host.
    public func continueToBlockedPage() {
        guard let blockedURL else { return }
        controller?.blocker.continueToBlockedPage(blockedURL, in: self)
        load(blockedURL)
    }

    /// Back to the page still showing under the card, or closes a page that has none.
    public func leaveBlockedPage() {
        if hasCommittedPage { blockedURL = nil } else { closeUncommittedPage() }
    }

    public func retryFailedLoad() {
        guard let loadError else { return }
        // A new load would queue behind the same stuck process. Ending the process comes
        // first, and the termination handler then reloads the page.
        if loadError.kind == .unresponsive, let view = primaryWebView, view.endWebContentProcess() {
            endedUnresponsiveProcess = true
            self.loadError = nil
            // Should WebKit not report the termination, reload anyway rather than leave a blank view.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                guard let self, self.endedUnresponsiveProcess else { return }
                self.endedUnresponsiveProcess = false
                self.refresh()
            }
            return
        }
        load(loadError.url)
    }

    /// Back to the page under the error page, or closes a page that has none.
    public func leaveFailedLoad() {
        if hasCommittedPage { loadError = nil } else { closeUncommittedPage() }
    }

    private func closeUncommittedPage() {
        if isDetached {
            onClose?()
        } else {
            controller?.close(itemID, archive: false)
        }
    }

    /// False until a page commits: a blocked first load leaves nothing to go back to.
    public var hasCommittedPage: Bool { primaryWebView?.backForwardList.currentItem != nil }

    /// Selects this page in the active window (a click inside the web view).
    public func activate() {
        guard let window = controller?.window(for: self) else { return }
        controller?.select(itemID, in: window)
    }

    public func updateNavigationState() {
        guard let webView = primaryWebView else { return }
        let newCanGoBack = webView.canGoBack
        let newCanGoForward = webView.canGoForward
        if newCanGoBack != canGoBack || newCanGoForward != canGoForward {
            canGoBack = newCanGoBack
            canGoForward = newCanGoForward
        }
    }

    /// KVO on canGoBack/canGoForward gives real-time updates. A single delayed check catches
    /// WebKit's back-forward list settling asynchronously after a commit.
    func updateNavigationStateEnhanced(source: String = "unknown") {
        updateNavigationState()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.updateNavigationState()
        }
    }

    public func updateTitle(_ newTitle: String) {
        let resolved = newTitle.isEmpty ? url.host ?? "New Tab" : newTitle
        guard resolved != title else { return }
        title = resolved
        controller?.pageTitleChanged(itemID: itemID, title: resolved)
        controller?.tabEvents?.tabPropertiesChanged(self, properties: [.title])
    }

    // MARK: - Observation

    public func setupNavigationStateObservers(for webView: WKWebView) {
        if !navigationStateObservedWebViews.contains(webView) {
            webView.addObserver(self, forKeyPath: "canGoBack", options: [.new, .initial], context: nil)
            webView.addObserver(self, forKeyPath: "canGoForward", options: [.new, .initial], context: nil)
            webView.addObserver(self, forKeyPath: "title", options: [.new], context: nil)
            webView.addObserver(self, forKeyPath: "fullscreenState", options: [.new], context: nil)
            // No URL observer: it fired during setup and overwrote restored URLs.
            // didCommit/didFinish own URL updates.
            navigationStateObservedWebViews.add(webView)
        }
    }

    func removeNavigationStateObservers(from webView: WKWebView) {
        if navigationStateObservedWebViews.contains(webView) {
            webView.removeObserver(self, forKeyPath: "canGoBack")
            webView.removeObserver(self, forKeyPath: "canGoForward")
            webView.removeObserver(self, forKeyPath: "title")
            webView.removeObserver(self, forKeyPath: "fullscreenState")
            navigationStateObservedWebViews.remove(webView)
        }
    }

    public override func observeValue(
        forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?,
        context: UnsafeMutableRawPointer?
    ) {
        if keyPath == "themeColor", let webView = object as? WKWebView {
            // Debounce: themeColor KVO fires several times during a page load.
            pendingThemeColorUpdate?.cancel()
            let item = DispatchWorkItem { [weak self, weak webView] in
                guard let self, let webView else { return }
                self.updateBackgroundColor(from: webView)
            }
            pendingThemeColorUpdate = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: item)
        } else if keyPath == "canGoBack" || keyPath == "canGoForward", object is WKWebView {
            updateNavigationState()
        } else if keyPath == "title", let webView = object as? WKWebView {
            // Real-time title updates from KVO (especially for SPAs)
            if let newTitle = webView.title, !newTitle.isEmpty, newTitle != title {
                updateTitle(newTitle)
            }
        } else if keyPath == "fullscreenState", let webView = object as? WKWebView {
            // The compositor skips its passes while fullscreen; catch up once the page is back.
            if webView.fullscreenState == .notInFullscreen { controller?.refreshWindows(showing: itemID) }
        } else {
            super.observeValue(forKeyPath: keyPath, of: object, change: change, context: context)
        }
    }

    // MARK: - Favicon

    /// Starts a favicon fetch when none has loaded yet, up to `maxFaviconRetries` failures.
    public func ensureFaviconLoaded() {
        guard !hasFavicon, !faviconFetchInFlight else { return }
        guard faviconFetchAttempts < Self.maxFaviconRetries else { return }
        faviconFetchInFlight = true
        Task { @MainActor in
            await fetchAndSetFavicon(for: url)
            faviconFetchInFlight = false
        }
    }

    /// Memory then disk cache, synchronously. Gives restored rows their favicon at once.
    func restoreFaviconFromCache() {
        guard url.scheme == "http" || url.scheme == "https", let host = FaviconCache.key(for: url) else { return }
        if let cached = FaviconCache.shared.image(for: host) ?? FaviconCache.shared.imageFromDiskSync(for: host) {
            favicon = SwiftUI.Image(platformImage: cached)
            hasFavicon = true
        }
    }

    func fetchAndSetFavicon(for url: URL) async {
        // A reader page shows no icon, and this fetch would follow redirects past its gate.
        if isQuiet { return }
        let defaultFavicon = SwiftUI.Image(systemName: "globe")
        guard SecurityRules.isWebLink(url), url.host != nil else {
            favicon = defaultFavicon
            return
        }
        let cacheKey = FaviconCache.key(for: url) ?? url.absoluteString

        // Show the cached icon at once, and refetch it once a day so a site's new icon replaces the old one.
        let cached = await FaviconCache.shared.cachedImage(for: cacheKey)
        if let cached {
            favicon = SwiftUI.Image(platformImage: cached)
            hasFavicon = true
            guard await FaviconCache.shared.isStale(cacheKey) else { return }
        }

        // One fetch per site at a time, however many load events ask for it.
        guard faviconFetchKey != cacheKey else { return }
        faviconFetchKey = cacheKey
        defer { if faviconFetchKey == cacheKey { faviconFetchKey = nil } }
        faviconFetchAttempts += 1

        // The icons the loaded page names, then the root /favicon.ico. The page itself is never
        // requested a second time: its address can carry a sign-in or one-time token, and a
        // second request would be one the content blocker and the page's cookies never saw.
        var candidates = await declaredIconURLs(for: url)
        if let root = URL(string: "/favicon.ico", relativeTo: url)?.absoluteURL { candidates.append(root) }
        for candidate in candidates.prefix(Self.maxFaviconCandidates) {
            guard let image = await Self.downloadImage(from: candidate) else { continue }
            // A private page's host must not reach ~/Library/Caches/FaviconCache.
            FaviconCache.shared.store(image, for: cacheKey, toDisk: !isPrivate)
            // The tab may have moved to another site while this was in flight.
            if FaviconCache.key(for: self.url) == cacheKey {
                favicon = SwiftUI.Image(platformImage: FaviconCache.shared.image(for: cacheKey) ?? image)
                hasFavicon = true
            }
            return
        }

        // A failed refresh keeps the cached icon; otherwise hasFavicon stays false so
        // ensureFaviconLoaded() can retry.
        if cached == nil, FaviconCache.key(for: self.url) == cacheKey { favicon = defaultFavicon }
    }

    private static let maxFaviconCandidates = 4
    private static let faviconWorld = WKContentWorld.world(name: "NookFavicon")
    private static let faviconScript = """
        const icons = [...document.querySelectorAll('link[rel]')]
            .filter(l => /(^|\\s)(icon|apple-touch-icon|apple-touch-icon-precomposed)(\\s|$)/i.test(l.rel) && l.href)
            .map(l => {
                const m = (l.getAttribute('sizes') || '').match(/(\\d+)x\\d+/i);
                return { href: l.href, size: m ? parseInt(m[1]) : (/apple-touch/i.test(l.rel) ? 180 : 32) };
            });
        return { ready: document.readyState !== 'loading', host: location.hostname, icons };
        """

    /// The icon addresses the loaded page declares, best first. Read from the page WebKit already
    /// has, in a world of its own, waiting a few seconds for the document's head to arrive.
    private func declaredIconURLs(for url: URL) async -> [URL] {
        for _ in 0..<25 {
            guard let webView = primaryWebView, FaviconCache.key(for: self.url) == FaviconCache.key(for: url) else { return [] }
            let result = try? await webView.callAsyncJavaScript(
                Self.faviconScript, arguments: [:], in: nil, contentWorld: Self.faviconWorld) as? [String: Any]
            if let result, result["ready"] as? Bool == true {
                guard (result["host"] as? String)?.lowercased() == url.host?.lowercased(),
                      let icons = result["icons"] as? [[String: Any]] else { return [] }
                // Largest first, but nothing past 256 points wide ahead of a sensible size.
                let ranked = icons.compactMap { icon -> (URL, Int)? in
                    guard let href = icon["href"] as? String, href.count < 2048, let link = URL(string: href),
                          SecurityRules.isWebLink(link), link.host != nil else { return nil }
                    let size = icon["size"] as? Int ?? 32
                    return (link, size > 256 ? 16 : size)
                }
                return ranked.sorted { $0.1 > $1.1 }.map(\.0)
            }
            try? await Task.sleep(for: .milliseconds(200))
        }
        return []
    }

    /// What every favicon is fetched with. No cookies, credentials or cache, so an icon endpoint
    /// cannot hand back an identifier that links one visit, or one private window, to the next;
    /// and Safari's user agent, so the request does not announce which browser sent it.
    private static let faviconSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 20
        if let agent = PlatformUserAgent.custom { config.httpAdditionalHeaders = ["User-Agent": agent] }
        return URLSession(configuration: config)
    }()

    private static let maxFaviconBytes = 2_000_000

    /// Downloads one icon. Web addresses only, and never anything large.
    public static func downloadImage(from url: URL) async -> PlatformImage? {
        guard SecurityRules.isWebLink(url) else { return nil }
        do {
            let (data, response) = try await faviconSession.data(from: url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  SecurityRules.isWebLink(http.url), data.count <= maxFaviconBytes,
                  let image = PlatformImage(data: data), FaviconCache.isVisible(image) else { return nil }
            return image
        } catch {
            return nil
        }
    }

    /// The site's own icon from its root, for a row whose page is not open: `/favicon.ico`, then
    /// `/apple-touch-icon.png` for a site whose `.ico` does not decode (Wikipedia's).
    public static func downloadRootIcon(for url: URL) async -> PlatformImage? {
        for path in ["/favicon.ico", "/apple-touch-icon.png"] {
            guard let root = URL(string: path, relativeTo: url)?.absoluteURL else { continue }
            if let image = await downloadImage(from: root) { return image }
        }
        return nil
    }

    // MARK: - Context Menu

    func deliverContextMenuPayload(_ payload: WebContextMenuPayload?) {
        pendingContextMenuPayload = payload
        if let webView = primaryWebView as? SessionWebView {
            webView.contextMenuPayloadDidUpdate(payload)
        }
    }

    // MARK: - Opening links

    /// Opens `url` in a new tab, in the background unless `foreground`, in this page's window and space, as a child of this tab
    /// (a trail). Used by "Open Link in New Tab" in the context menu, a middle click and a
    /// Command-click on a link.
    /// A private window's own tree keeps the link inside that window.
    ///
    /// The URL comes from the page's own markup, so the scheme is checked here rather
    /// than at each caller: a page must not be able to talk Nook into opening a tab on
    /// `javascript:`, `data:` or `file:`.
    /// ponytail: http(s) only. Widen if someone reports a legitimate scheme.
    public func openInNewTab(_ url: URL, title: String? = nil, foreground: Bool = false) {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return }
        guard let tabs = controller, let window = tabs.window(for: self) else { return }
        tabs.open(url: url, in: window, placement: foreground ? .newTab : .background, from: itemID, title: title)
    }

    // MARK: - Equality

    public override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? PageSession else { return false }
        return itemID == other.itemID
    }

    public override var hash: Int { itemID.hashValue }
}

private extension WKWebView {
    /// `_isDisplayingPDF`, private since macOS 15 and iOS 18. Only a getter name exists, so KVC
    /// on `_displayingPDF` throws. Shared by both platforms since navigation code is; only macOS
    /// draws controls from it.
    var nookIsDisplayingPDF: Bool {
        let selector = NSSelectorFromString("_isDisplayingPDF")
        guard responds(to: selector) else { return false }
        typealias Getter = @convention(c) (AnyObject, Selector) -> Bool
        return unsafeBitCast(method(for: selector), to: Getter.self)(self, selector)
    }

    /// `_killWebContentProcessAndResetState`, private: ends this view's web process, which WebKit
    /// reports as a termination. False when the call is not there.
    func endWebContentProcess() -> Bool {
        let selector = NSSelectorFromString("_killWebContentProcessAndResetState")
        guard responds(to: selector) else { return false }
        typealias Call = @convention(c) (AnyObject, Selector) -> Void
        unsafeBitCast(method(for: selector), to: Call.self)(self, selector)
        return true
    }

    /// `_clearBackForwardCache`, private on both platforms.
    func nookClearBackForwardCache() {
        let selector = NSSelectorFromString("_clearBackForwardCache")
        guard responds(to: selector) else { return }
        typealias Call = @convention(c) (AnyObject, Selector) -> Void
        unsafeBitCast(method(for: selector), to: Call.self)(self, selector)
    }
}
