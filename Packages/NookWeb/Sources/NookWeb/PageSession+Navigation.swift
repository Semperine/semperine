// Licensed under GPL-3.0. See LICENSE.
//
//  PageSession+Navigation.swift
//  Nook
//
//  Navigation delegate, downloads and find in page for a PageSession.
//

import OSLog
import SwiftUI
import WebKit
import NookBlocker
// MARK: - WKNavigationDelegate
extension PageSession: WKNavigationDelegate {

    // MARK: - Loading Start
    public func webView(
        _ webView: WKWebView,
        didStartProvisionalNavigation navigation: WKNavigation!
    ) {
        loadingState = .didStartProvisionalNavigation
        blockedURL = nil
        // A refresh or redirect the page under the error page starts leaves it up until that commits.
        if nookBeganNavigation { loadError = nil }
        nookBeganNavigation = false
        controller?.tabEvents?.tabPropertiesChanged(self, properties: [.loading])

        if let newURL = webView.url {
            // Only reset for actual URL changes, not just reloads
            if newURL.absoluteString != self.url.absoluteString {
                hasAudioContent = false
                hasPlayingAudio = false
                // Note: isAudioMuted is preserved to maintain user's mute preference
                // Reset sampled domain to force resampling on new page
                if let newDomain = extractDomain(from: newURL),
                   newDomain != lastSampledDomain {
                    lastSampledDomain = nil
                    lastTopBarDomain = nil
                }
            }
            // `url` is what the address bar shows, and it moves only when a page commits. A load
            // Semperine began already set it in `load`. A load the page began must not: a page that
            // navigates to a host which never answers would sit under that host's name.
        }
    }

    // MARK: - Content Committed
    public func webView(
        _ webView: WKWebView,
        didCommit navigation: WKNavigation!
    ) {
        loadingState = .didCommit
        #if os(macOS)
        // A page paints its own background from its first commit on; a blank page paints none.
        webView.setDrawsPageBackground(!Self.isBlankPage(webView.url))
        #endif
        locationAnswersThisPage = [:]
        loadError = nil
        nookBeganNavigation = false
        navigationRewrites = 0
        linkPreview = nil
        isReaderShown = false
        pdfLoadStateChanged(webView)
        if let capture = devCapture {
            capture.reset()
            if let url = webView.url, controller?.blocker.isEnabled == true {
                let rules = controller?.blocker.advancedRulesEngine.pageRules(for: url)
                capture.pageRules = rules.map { DevPageRules(procedural: $0.procedural, scriptletCode: $0.scriptlets) }
            }
        }
        // First commit of the process is the launch-to-first-paint mark; later ones no-op.
        LaunchMetrics.markFirstPaint()
        controller?.tabEvents?.tabPropertiesChanged(self, properties: [.loading])
        // A new page gets its dialogs back, and asks again before downloading more than once.
        jsDialogCount = 0
        jsDialogsSuppressed = false
        stayedOnPageAt = nil
        closeAskedByPerson = nil
        downloadsThisPage = 0
        // The answer to "may this site download" lasts while the tab stays on the site, so a page
        // cannot get a fresh free download by reloading itself.
        if webView.url?.host != downloadAnswerHost {
            moreDownloadsAllowed = nil
            downloadAnswerHost = webView.url?.host
        }
        resetTranslation()

        if let newURL = webView.url {
            self.url = newURL
            controller?.pageCommitted(itemID: itemID, url: newURL)
            controller?.sessionDelegate?.navigateAcrossWindows(itemID, to: newURL)
            // At commit, before first paint, so a zoomed site never flashes at 100%.
            controller?.sessionDelegate?.loadZoom(for: itemID)
            // Update website shortcut detector with new URL; it follows the window's tab, not Peek.
            if !isDetached { controller?.sessionDelegate?.shortcutDetectorDidNavigate(to: newURL) }
            // Grant extension access to the committed URL. This is critical for
            // server-side redirects (e.g. appstoreconnect.apple.com → idmsa.apple.com)
            // where decidePolicyFor only granted access to the initial URL, not the
            // redirect target. Without this, content scripts can't inject on the
            // redirected page and chrome.tabs.query() won't return the URL.
            controller?.tabEvents?.grantAccess(to: newURL, for: self)
            controller?.tabEvents?.tabPropertiesChanged(self, properties: [.URL])
        }
    }

    // MARK: - Loading Success
    public func webView(
        _ webView: WKWebView,
        didFinish navigation: WKNavigation!
    ) {
        loadingState = .didFinish
        pdfLoadStateChanged(webView)
        controller?.tabEvents?.tabPropertiesChanged(self, properties: [.loading])

        if let newURL = webView.url {
            self.url = newURL
            // Grant extension access to the final URL after all redirects.
            // decidePolicyFor only grants access to the initial navigation URL;
            // server-side redirects land here with a different URL that needs
            // its own grant for content scripts and chrome.tabs.query().
            controller?.tabEvents?.grantAccess(to: newURL, for: self)
            controller?.tabEvents?.tabPropertiesChanged(self, properties: [.URL])

            // Wake MV3 background workers so they can process the new page
            // (autofill detection, badge count updates, etc.)
            controller?.tabEvents?.wakeBackgroundWorkers(for: self)

            // Extension diagnostics: check content scripts, background worker, and messaging
            #if DEBUG
            controller?.tabEvents?.diagnose(for: webView, url: newURL)
            #endif
            // The final URL after redirects.
            controller?.pageCommitted(itemID: itemID, url: newURL)
            controller?.sessionDelegate?.navigateAcrossWindows(itemID, to: newURL)

            // CHROME WEB STORE INTEGRATION: Inject script after navigation
            injectWebStoreScriptIfNeeded(for: newURL, in: webView)

        }

        // CRITICAL: Update navigation state after back/forward navigation
        updateNavigationStateEnhanced(source: "didFinish")

        webView.evaluateJavaScript("document.title") {
            [weak self] result, error in
            // evaluateJavaScript completion runs on main thread; no dispatch needed
            if let title = result as? String {
                self?.updateTitle(title)

                // Add to profile-aware history after title is updated
                if let currentURL = webView.url {
                    let profile = self?.profile
                    let profileId = profile?.id ?? self?.controller?.sessionDelegate?.currentProfile?.id
                    let isEphemeral = self?.isPrivate == true || self?.isAgentPage == true || profile?.isEphemeral == true
                    self?.controller?.history?.addVisit(
                        url: currentURL,
                        title: title,
                        timestamp: Date(),
                        tabId: self?.id,
                        profileId: profileId,
                        isEphemeral: isEphemeral
                    )
                    self?.schedulePageTextCapture(in: webView, sameDocument: false)
                }
            }
        }

        // Fetch favicon after page loads
        if let currentURL = webView.url {
            Task { @MainActor in
                await self.fetchAndSetFavicon(for: currentURL)
            }
        }

        injectPageObservers(into: webView)
        offerTranslationIfNeeded()
        updateNavigationStateEnhanced(source: "didCommit")

        // Trigger background color extraction after page fully loads
        // Wait a bit for rendering to complete
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self, weak webView] in
            guard let self = self, let webView = webView else { return }
            // Only sample if page is still loaded (not navigating away)
            if self.loadingState == .didFinish {
                self.updateBackgroundColor(from: webView)
                // Extract top bar color once per page load (resamples on any navigation)
                self.extractTopBarColor(from: webView)
            }
        }

        // Apply mute state using MuteableWKWebView if the tab was previously muted
        if isAudioMuted {
            setMuted(true)
        }
        
        // Check for OAuth completion and auto-close if needed
        if isOAuthFlow, let currentURL = webView.url {
            checkOAuthCompletion(url: currentURL)
        }
    }

    // MARK: - Loading Failed (after content started loading)
    public func webView(
        _ webView: WKWebView,
        didFail navigation: WKNavigation!,
        withError error: Error
    ) {
        loadingState = .didFail(error)

        updateNavigationStateEnhanced(source: "didFail")
    }

    // MARK: - Address Changed Without a Load

    /// WebKit's own report, after it has the new address: pushState, replaceState, the Navigation
    /// API, a fragment, Back within a page. The only source: a page-world script that patched
    /// `history.pushState` marked the browser to every site and was removed (2026-12-09).
    @objc(_webView:navigation:didSameDocumentNavigation:)
    func webView(_ webView: WKWebView, navigation: WKNavigation?, didSameDocumentNavigation type: Int) {
        addressChangedWithoutLoad(in: webView)
    }

    // MARK: - Unresponsive Page

    /// How long a page may stay unresponsive before the error page offers to reload it. WebKit
    /// reports a page after about three seconds without an answer, which a busy page can
    /// recover from on its own.
    private static let unresponsiveGrace: TimeInterval = 10

    /// The web process stopped answering input. If it is still silent after the grace period
    /// the error page covers it, with Wait and Reload. An agent or reader page has nobody to
    /// offer that to.
    @objc(_webViewWebProcessDidBecomeUnresponsive:)
    func webViewWebProcessDidBecomeUnresponsive(_ webView: WKWebView) {
        responsivenessChanges += 1
        guard webView === primaryWebView, !isAgentPage, !isQuiet else { return }
        let change = responsivenessChanges
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.unresponsiveGrace) { [weak self, weak webView] in
            guard let self, let webView, change == self.responsivenessChanges, webView === self.primaryWebView,
                  self.loadError == nil else { return }
            self.loadError = PageLoadError(url: webView.url ?? self.url, kind: .unresponsive)
        }
    }

    /// The page answered again: the error page for it goes, and any pending check is void.
    @objc(_webViewWebProcessDidBecomeResponsive:)
    func webViewWebProcessDidBecomeResponsive(_ webView: WKWebView) {
        responsivenessChanges += 1
        if webView === primaryWebView, loadError?.kind == .unresponsive { loadError = nil }
    }

    // MARK: - Web Process Crash Recovery
    public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // Any wait on an unresponsive process ends with the process.
        responsivenessChanges += 1
        if loadError?.kind == .unresponsive { loadError = nil }
        // Reload on the error page ended a stuck process on purpose. That is not a crash:
        // load the page again now, with no backoff and no mark against the tab.
        if endedUnresponsiveProcess, webView === primaryWebView {
            endedUnresponsiveProcess = false
            loadingState = .idle
            if webView.backForwardList.currentItem == nil || webView.reload() == nil {
                PageSession.loadPage(url, in: webView)
            }
            return
        }
        let now = Date()
        // Reset crash counter if last crash was more than 30 seconds ago (new crash burst)
        if now.timeIntervalSince(lastWebProcessCrashDate) > 30 {
            webProcessCrashCount = 0
        }
        webProcessCrashCount += 1
        lastWebProcessCrashDate = now

        Self.log.error("WebContent process terminated for item \(self.itemID.uuidString, privacy: .public) (crash #\(self.webProcessCrashCount) in window)")
        loadingState = .idle

        // No window shows this tab: unload instead of respawning a process in the background
        // (often the system reclaiming memory). Selecting the tab restores its saved URL.
        if controller?.webViews != nil, webView === primaryWebView {
            var views = controller?.webViews?.allWebViews(for: itemID) ?? []
            views.append(webView)
            if views.allSatisfy({ $0.window == nil }) {
                controller?.unload(itemID)
                return
            }
        }

        // Hard stop after 4 crashes in a 30-second window — the system is in a bad state
        // (e.g., XPC services unavailable after sleep/wake) and retrying is making it worse.
        // Leave the view without a process; Reload (or unloading the tab) tries again.
        // Loading about:blank here would overwrite and persist the tab's real URL.
        guard webProcessCrashCount <= 4 else {
            Self.log.error("Giving up on item \(self.itemID.uuidString, privacy: .public) after \(self.webProcessCrashCount) consecutive crashes")
            // The view is blank now. The error page says why and offers Reload; only the view
            // that owns the page reports it, not a clone in another window.
            if webView === primaryWebView { loadError = PageLoadError(url: url, kind: .crashed) }
            return
        }

        // Delay reload with exponential backoff. Immediately reloading spawns a new web process
        // into the same broken XPC state, causing a tight crash loop. The delay gives launchservicesd
        // and other XPC services time to finish restarting after a system wake.
        let delay = Double(webProcessCrashCount) * 2.0 // 2s, 4s, 6s, 8s
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak webView] in
            // Skip views released or unloaded while waiting.
            guard let self, let webView, (webView.navigationDelegate as AnyObject?) === self else { return }
            // reload() does nothing when the crash happened before any page committed.
            if webView.backForwardList.currentItem == nil || webView.reload() == nil {
                PageSession.loadPage(self.url, in: webView)
            }
        }
    }

    // MARK: - Loading Failed (before content started loading)
    public func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        loadingState = .didFailProvisionalNavigation(error)
        let attempted = url
        if Self.isBlockedByContentBlocker(error) {
            blockedURL = (error as NSError).userInfo[NSURLErrorFailingURLErrorKey] as? URL ?? attempted
        }

        // didStartProvisionalNavigation moved `url` to the attempted URL. A navigation that
        // never commits (download response, Stop, network error) must not become the URL
        // that is persisted and restored; the view still shows the committed page. When a
        // newer navigation superseded this one, isLoading is still true and that one owns `url`.
        if !webView.isLoading, let committed = webView.url, committed != url {
            url = committed
            controller?.tabEvents?.tabPropertiesChanged(self, properties: [.URL])
            controller?.pageCommitted(itemID: itemID, url: committed)
        }
        // A newer load (WebKit's HTTP fallback, a typed address) still running owns the page.
        // A failure with no error page (a cancel) leaves one that is already up.
        if !webView.isLoading {
            if let failure = PageLoadError(error: error, attempted: attempted) { loadError = failure }
            nookBeganNavigation = false
        }

        updateNavigationStateEnhanced(source: "didFailProvisional")
    }

    /// A rewrite stands in for the navigation it cancelled, so it begins from the same side.
    private func loadRewrite(_ url: URL, in webView: WKWebView) {
        let nookBegan = nookBeganNavigation
        webView.load(URLRequest(url: url))
        nookBeganNavigation = nookBegan
    }

    /// WebKitErrorFrameLoadBlockedByContentBlocker, which WebKit keeps private.
    static func isBlockedByContentBlocker(_ error: Error) -> Bool {
        let error = error as NSError
        return error.domain == "WebKitErrorDomain" && error.code == 104
    }

    public func webView(
        _ webView: WKWebView,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        // An agent page gets no sign-in dialog over the person's window.
        if !isAgentPage, controller?.sessionDelegate?.handleAuthenticationChallenge(
            challenge,
            for: self,
            completionHandler: completionHandler
        ) == true {
            return
        }

        completionHandler(.performDefaultHandling, nil)
    }

    public func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        preferences: WKWebpagePreferences,
        decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void
    ) {
        if navigationAction.targetFrame?.isMainFrame == true, let url = navigationAction.request.url {
            applyProtection(to: preferences, for: url)
            #if os(iOS)
            preferences.preferredContentMode = prefersDesktopSite ? .desktop : .recommended
            #endif
        }
        self.webView(webView, decidePolicyFor: navigationAction) { decisionHandler($0, preferences) }
    }

    public func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        // mailto:, tel: and app schemes go to the system. Only a real click on a link opens one
        // straight away; a scripted `a.click()` is also `.linkActivated`, so the gesture decides.
        // A subframe needs that click too, and everything else asks, one sheet at a time.
        // semperine:// is for other apps. A page never triggers it, in any frame.
        if navigationAction.request.url?.scheme?.lowercased() == NookURLCommand.scheme {
            decisionHandler(.cancel)
            return
        }
        // A quiet page asks its gate first, in every frame, so nothing it reads can send it to
        // this network. A passed address comes back through here once and goes on.
        if isQuiet, let url = navigationAction.request.url, let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https", gatePassedURL != url
        {
            guard let gate = navigationGate else { return decisionHandler(.cancel) }
            let isMainFrame = navigationAction.targetFrame?.isMainFrame == true
            Task { @MainActor [weak self] in
                guard let self, await gate(url) else {
                    // WebKit reports no failure for a cancelled policy decision; say so, so a reader waiting on the load stops.
                    if isMainFrame { self?.loadingState = .didFailProvisionalNavigation(URLError(.cancelled)) }
                    return decisionHandler(.cancel)
                }
                self.gatePassedURL = url
                self.webView(webView, decidePolicyFor: navigationAction, decisionHandler: decisionHandler)
                self.gatePassedURL = nil
            }
            return
        }
        // The main frame, or no frame yet: a provider may finish in a window it opens.
        if navigationAction.targetFrame?.isMainFrame != false, let url = navigationAction.request.url,
           navigationInterceptor?(url) == true {
            decisionHandler(.cancel)
            return
        }
        if let url = navigationAction.request.url, let scheme = url.scheme?.lowercased(),
           !WKWebView.handlesURLScheme(scheme), scheme != "webkit-extension", scheme != "safari-web-extension"
        {
            decisionHandler(.cancel)
            // An agent page never opens another app or asks the person to.
            if isAgentPage { return }
            let gesture = navigationAction.nookIsUserInitiated
            let clicked = gesture && navigationAction.navigationType == .linkActivated
            guard navigationAction.targetFrame?.isMainFrame != false || clicked, canOpenWithSystem(url) else { return }
            // Safari asks before any page hands a link to another app; so does this. Mail and
            // phone links are the everyday exception, and only on a person's own gesture.
            if gesture && (scheme == "mailto" || scheme == "tel") {
                openWithSystem(url)
            } else if !externalAppConfirmPending, !jsDialogsSuppressed, let alerts = controller?.alerts {
                externalAppConfirmPending = true
                let message = systemAppName(for: url).map { "Open this link in \($0)?" } ?? "Open this link in another app?"
                // The target frame, not `sourceFrame`, which is nil for loads the app started.
                let host = navigationAction.targetFrame?.securityOrigin.host ?? ""
                alerts.presentConfirm(
                    message: message, host: host.isEmpty ? (webView.url?.host ?? "") : host, over: webView,
                    onSuppress: nextDialogSuppressor()
                ) { [weak self] in
                    self?.externalAppConfirmPending = false
                    if $0 { openWithSystem(url) }
                }
            }
            return
        }

        // An extension page's view cannot show a web page, so a link out of one gets a new view.
        if viewExtensionOrigin != nil, webView === primaryWebView, navigationAction.targetFrame?.isMainFrame == true,
           let url = navigationAction.request.url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
           (navigationAction.request.httpMethod ?? "GET") == "GET"
        {
            decisionHandler(.cancel)
            DispatchQueue.main.async { [weak self] in self?.load(url) }
            return
        }

        if let url = navigationAction.request.url,
            navigationAction.targetFrame?.isMainFrame == true
        {
            devCapture?.markNavigationStart()
            // urlskip= goes past a known redirector; an AMP viewer or cache address goes to the
            // publisher's page; $removeparam restarts without tracking parameters. Each
            // replacement comes back through here, so they combine. Past three
            // rewrites the server is redirecting back to the original (Reddit's /hot/), so let it load.
            let mayRewrite = navigationRewrites < 3
            if mayRewrite, navigationAction.navigationType != .backForward,
               (navigationAction.request.httpMethod ?? "GET") == "GET",
               let replacement = controller?.blocker.urlSkipTarget(for: url, from: self.url, tab: self)
                   ?? (removesTrackingFromLinks ? controller?.blocker.publisherPage(for: url, tab: self)
                        ?? controller?.blocker.strippedTrackingParams(for: url, tab: self) : nil)
            {
                if let capture = devCapture {
                    let skipped = replacement.host != url.host
                    capture.recordBlock(DevBlockEntry(action: skipped ? .skippedRedirect : .strippedParams,
                                                      url: url.absoluteString, target: replacement.absoluteString))
                }
                navigationRewrites += 1
                decisionHandler(.cancel)
                loadRewrite(replacement, in: webView)
                return
            }

            // Grant extension access to this URL BEFORE navigation starts
            // so content scripts can inject at document_start
            controller?.tabEvents?.grantAccess(to: url, for: self)

            // Setup content blocker scripts before navigation starts
            controller?.blocker.setupContentBlockerScripts(for: url, in: webView, tab: self)
        }

        // Check for Option+click to trigger Peek for any link. Inside Peek or a mini window
        // the link just loads there.
        if let url = navigationAction.request.url,
            navigationAction.navigationType == .linkActivated,
            isOptionKeyDown, !isDetached
        {

            // Trigger Peek instead of normal navigation
            decisionHandler(.cancel)
            RunLoop.current.perform { [weak self] in
                guard let self else { return }
                self.controller?.sessionDelegate?.presentPeek(url: url, from: self)
            }
            return
        }

        // A click on a link or a submitted form. WebKit's gesture flag alone is not enough: it also
        // covers a script that changes `location` shortly after the page loads.
        let clicked = SecurityRules.isClickedNavigation(
            userInitiated: navigationAction.nookIsUserInitiated,
            isLinkOrForm: navigationAction.navigationType == .linkActivated || navigationAction.navigationType == .formSubmitted)
        if clicked, let url = navigationAction.request.url {
            clickedRequestURLs = Array((clickedRequestURLs + [url]).suffix(8))
        }

        if navigationAction.shouldPerformDownload {
            allowDownload(clicked: clicked, in: webView) { decisionHandler($0 ? .download : .cancel) }
            return
        }

        // A favorite or pinned tab stays on its site: a clicked link to another site opens in Peek,
        // as its target=_blank links do. Sign-in pages still load here so the login lands in the tab.
        if navigationAction.navigationType == .linkActivated,
           navigationAction.targetFrame?.isMainFrame == true, !isDetached,
           let url = navigationAction.request.url, !OAuthDetector.isLikelyOAuthURL(url),
           shouldRedirectToPeek(url: url)
        {
            decisionHandler(.cancel)
            RunLoop.current.perform { [weak self] in
                guard let self else { return }
                self.controller?.sessionDelegate?.presentPeek(url: url, from: self)
            }
            return
        }

        decisionHandler(.allow)
    }

    public func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        let http = navigationResponse.response as? HTTPURLResponse
        let attachment = http?.value(forHTTPHeaderField: "Content-Disposition")?.lowercased().contains("attachment") == true
        if attachment || (navigationResponse.isForMainFrame && !navigationResponse.canShowMIMEType) {
            // A redirected click loses its URL here and counts as unclicked: the first still goes.
            let url = navigationResponse.response.url
            let clicked = url.map { clickedRequestURLs.contains($0) } ?? false
            if let url { clickedRequestURLs.removeAll { $0 == url } }
            allowDownload(clicked: clicked, in: webView) { decisionHandler($0 ? .download : .cancel) }
            return
        }

        if navigationResponse.isForMainFrame {
            pageAskedNotToStore = http?.value(forHTTPHeaderField: "Cache-Control")?.lowercased().contains("no-store") == true
            mainResponse = http.map { http in
                var headers: [String: String] = [:]
                for case (let name as String, let value as String) in http.allHeaderFields { headers[name.lowercased()] = value }
                return (http.url?.absoluteString ?? "", http.statusCode, headers)
            }
        }
        decisionHandler(.allow)
    }

    /// A clicked download goes, and so does a page's first. Further ones nobody clicked ask once per
    /// page, so an ad frame or script cannot fill the Downloads folder.
    func allowDownload(clicked: Bool, in webView: WKWebView, _ decide: @escaping (Bool) -> Void) {
        if isQuiet { return decide(false) }
        downloadsThisPage += 1
        if clicked || moreDownloadsAllowed == true { return decide(true) }
        guard moreDownloadsAllowed == nil, !isAgentPage, let alerts = controller?.alerts else { return decide(false) }
        downloadDecisionsWaiting.append(decide)
        guard downloadDecisionsWaiting.count == 1 else { return }
        let host = webView.url?.host ?? "this page"
        // Holds self until the sheet closes: WebKit throws if a decision handler is never called.
        alerts.presentQuestion(
            "Allow \(host) to download files?",
            detail: "The page started a download you didn't click.",
            allowTitle: "Allow", denyTitle: "Don't Allow", over: webView
        ) { allowed in
            self.moreDownloadsAllowed = allowed
            let waiting = self.downloadDecisionsWaiting
            self.downloadDecisionsWaiting = []
            waiting.forEach { $0(allowed) }
        }
    }

    //MARK: - Downloads
    public func webView(
        _ webView: WKWebView,
        navigationAction: WKNavigationAction,
        didBecome download: WKDownload
    ) {
        let originalURL = navigationAction.request.url ?? URL(string: "https://example.com")!
        let suggestedFilename = navigationAction.request.url?.lastPathComponent ?? "download"


        controller?.sessionDelegate?.addDownload(
            download, originalURL: originalURL, suggestedFilename: suggestedFilename)
    }

    public func webView(
        _ webView: WKWebView,
        navigationResponse: WKNavigationResponse,
        didBecome download: WKDownload
    ) {
        let originalURL = navigationResponse.response.url ?? URL(string: "https://example.com")!
        let suggestedFilename = navigationResponse.response.url?.lastPathComponent ?? "download"


        controller?.sessionDelegate?.addDownload(
            download, originalURL: originalURL, suggestedFilename: suggestedFilename)
    }
}

// MARK: - Page Text for History Search
extension PageSession {
    private static let pageTextWorld = WKContentWorld.world(name: "NookHistoryText")
    /// Nothing from a page with a password field: sign-in and account pages stay out of history.
    private static let pageTextScript = """
        (() => document.querySelector('input[type=password]') ? null
            : [document.title, ((document.body && document.body.innerText) || '').trim().slice(0, 20000)])()
        """

    /// Reads the page's text into history search once it has settled. A same-document
    /// navigation reads again only when the path changed.
    func schedulePageTextCapture(in webView: WKWebView, sameDocument: Bool) {
        guard let url = webView.url, url.scheme == "http" || url.scheme == "https",
              !isPrivate, !isAgentPage, !pageAskedNotToStore,
              controller?.settings.searchPageTextInHistory == true else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + (sameDocument ? 1.5 : 1)) { [weak self, weak webView] in
            guard let self, let webView, webView.url == url, !webView.isLoading, !self.isDisplayingPDF,
                  self.profile?.isEphemeral != true, !self.pageAskedNotToStore,
                  self.controller?.settings.searchPageTextInHistory == true else { return }
            if let last = self.lastTextCapture {
                if sameDocument, last.url.host == url.host, last.url.path == url.path { return }
                if !sameDocument, last.url == url, Date().timeIntervalSince(last.at) < 5 { return }
            }
            self.lastTextCapture = (url, Date())
            webView.evaluateJavaScript(Self.pageTextScript, in: nil, in: Self.pageTextWorld) { [weak self] result in
                guard case .success(let value) = result, let parts = value as? [String], parts.count == 2,
                      parts[1].utf16.count >= 100 else { return }
                self?.controller?.history?.recordPageText(url: url, title: parts[0], body: parts[1])
            }
        }
    }
}

// MARK: - Find in Page
extension PageSession {
    public typealias FindResult = Result<(matchCount: Int, currentIndex: Int), Error>
    public typealias FindCompletion = @Sendable (FindResult) -> Void

    /// The view the active window shows for this page.
    private var findTarget: WKWebView? {
        if let window = controller?.windowRegistry.activeWindow?.id,
           let found = controller?.webViews?.webView(for: itemID, in: window) {
            return found
        }
        return primaryWebView
    }

    /// Searches for what has been typed so far. The match in front stays the match in front
    /// as the words grow, rather than each letter typed stepping on to the next one.
    public func findInPage(_ text: String, completion: @escaping FindCompletion) {
        find(text, backwards: false, steps: false, completion: completion)
    }

    public func findNextInPage(completion: @escaping FindCompletion) {
        guard let text = findBridge?.text else { return completion(.success((0, 0))) }
        find(text, backwards: false, completion: completion)
    }

    public func findPreviousInPage(completion: @escaping FindCompletion) {
        guard let text = findBridge?.text else { return completion(.success((0, 0))) }
        find(text, backwards: true, completion: completion)
    }

    public func clearFindInPage() {
        findBridge?.finish((0, 0))
        findBridge = nil
        guard let webView = findTarget else { return }
        let hide = NSSelectorFromString("_hideFindUI")
        if webView.responds(to: hide) { webView.perform(hide) }
        // WebKit leaves the last match selected, handles and all. The call runs in the app's
        // own script world and reads nothing from the page.
        webView.evaluateJavaScript("getSelection().removeAllRanges(); 0", in: nil, in: .defaultClient) { _ in }
        // WebKit clears a little less than it painted and leaves slivers of yellow. A zoom
        // that differs by a thousandth for one frame makes it draw the page afresh, without
        // a touch to the page's document.
        let zoom = webView.pageZoom
        webView.pageZoom = zoom * 1.001
        Task { @MainActor [weak webView] in
            try? await Task.sleep(for: .milliseconds(60))
            if let webView, abs(webView.pageZoom - zoom * 1.001) < 0.0001 { webView.pageZoom = zoom }
        }
    }

    /// WebKit's own find, the one Safari uses. It draws its highlights over the page and never
    /// touches the page's document, so a page cannot watch what is being searched for. The
    /// script this replaces wrapped every match in a span the page could observe.
    private func find(_ text: String, backwards: Bool, steps: Bool = true, completion: @escaping FindCompletion) {
        guard let webView = findTarget, !text.isEmpty else { return completion(.success((0, 0))) }
        let findString = NSSelectorFromString("_findString:options:maxCount:")
        let setDelegate = NSSelectorFromString("_setFindDelegate:")
        guard webView.responds(to: findString), webView.responds(to: setDelegate) else {
            // No counting without the private call: report found or not.
            let configuration = WKFindConfiguration()
            configuration.backwards = backwards
            configuration.caseSensitive = false
            configuration.wraps = true
            webView.find(text, configuration: configuration) { result in
                completion(.success(result.matchFound ? (1, 1) : (0, 0)))
            }
            return
        }
        let bridge = findBridge ?? PageFindBridge()
        findBridge = bridge
        bridge.finish(nil)
        bridge.text = text
        bridge.completion = completion
        webView.perform(setDelegate, with: bridge)
        // _WKFindOptions: case insensitive, wrap around, find indicator, highlight, match index.
        var options: UInt = 1 << 0 | 1 << 4 | 1 << 6 | 1 << 7 | 1 << 9
        if backwards { options |= 1 << 3 }
        // No index change: the search starts from the match already in front.
        if !steps { options |= 1 << 8 }
        typealias Find = @convention(c) (AnyObject, Selector, NSString, UInt, UInt) -> Void
        unsafeBitCast(webView.method(for: findString), to: Find.self)(webView, findString, text as NSString, options, 1000)
    }
}

/// Receives WebKit's find results (`_WKFindDelegate`, matched by method name).
@MainActor
final class PageFindBridge: NSObject {
    var text: String?
    var completion: PageSession.FindCompletion?

    /// Answers the waiting caller once. `nil` drops it unanswered when a newer search replaces it.
    func finish(_ result: (Int, Int)?) {
        let waiting = completion
        completion = nil
        if let result { waiting?(.success((matchCount: result.0, currentIndex: result.1))) }
    }

    @objc(_webView:didFindMatches:forString:withMatchIndex:)
    func webView(_ webView: WKWebView, didFindMatches matches: UInt, forString string: NSString, withMatchIndex index: Int) {
        guard string as String == text else { return }
        // WebKit reports "more than the cap" as UInt.max.
        let count = matches > 1000 ? 1000 : Int(matches)
        finish((count, index >= 0 ? index + 1 : (count > 0 ? 1 : 0)))
    }

    @objc(_webView:didFailToFindString:)
    func webView(_ webView: WKWebView, didFailToFindString string: NSString) {
        guard string as String == text else { return }
        finish((0, 0))
    }

    @objc(_webView:didCountMatches:forString:)
    func webView(_ webView: WKWebView, didCountMatches matches: UInt, forString string: NSString) {}
}

private extension WKNavigationAction {
    /// `_isUserInitiated`: true only inside a real user gesture. Without it, nothing counts as one.
    var nookIsUserInitiated: Bool {
        let selector = NSSelectorFromString("_isUserInitiated")
        guard responds(to: selector) else { return false }
        typealias Getter = @convention(c) (AnyObject, Selector) -> Bool
        return unsafeBitCast(method(for: selector), to: Getter.self)(self, selector)
    }
}
