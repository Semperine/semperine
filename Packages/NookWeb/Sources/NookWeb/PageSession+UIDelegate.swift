// Licensed under GPL-3.0. See LICENSE.
//
//  PageSession+UIDelegate.swift
//  Nook
//
//  Popups, OAuth windows, JavaScript panels, file upload and full screen for a PageSession.
//

import SwiftUI
import UniformTypeIdentifiers
import WebKit
import NookBlocker
import NookSettings
extension PageSession {
    func isLikelyOAuthOrExternalWindow(url: URL, windowFeatures: WKWindowFeatures) -> Bool {
        if OAuthDetector.isLikelyOAuthPopupURL(url) { return true }

        // If the popup has explicit dimensions AND is cross-origin, it's likely a sign-in window.
        // Same-origin popups with dimensions (e.g. log viewers, help windows) should open normally.
        if let width = windowFeatures.width, let height = windowFeatures.height,
            width.doubleValue > 0 && height.doubleValue > 0
        {
            let currentHost = self.url.host?.lowercased()
            let popupHost = url.host?.lowercased()
            if currentHost != popupHost {
                return true
            }
        }

        return false
    }

    // MARK: - Peek Detection

    /// Option always peeks, and so does any web link on one of Look It Up's pages. Otherwise only a
    /// favorite or pinned tab peeks, for a link to another site, so the page it keeps in the
    /// sidebar stays put; a regular tab opens a new tab.
    func shouldRedirectToPeek(url: URL) -> Bool {
        if isAgentPage { return false }
        if isOptionKeyDown { return true }
        guard controller?.isSynced(itemID) == true, let from = self.url.host, let to = Self.destinationHost(of: url)
        else { return false }
        return !Self.isSameSite(from, to)
    }

    /// Where a link really goes. A site's own redirector (l.facebook.com/l.php?u=,
    /// youtube.com/redirect?q=) carries the destination in its query; judge the link by that.
    /// ponytail: the u, q and url parameters only; add a redirector's own name if one is missed.
    static func destinationHost(of url: URL) -> String? {
        let carried = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
            .first { ["u", "q", "url"].contains($0.name) }?.value
            .flatMap(URL.init(string:))
        guard let carried, carried.scheme == "http" || carried.scheme == "https" else { return url.host }
        return carried.host
    }

    // No public suffix list: hosts match when one equals or contains the other, so a page on a
    // bare shared suffix (github.io) would match its subdomains, and sibling subdomains
    // (mail.google.com, docs.google.com) count as different sites. Use a PSL if that proves wrong.
    public static func isSameSite(_ lhs: String?, _ rhs: String?) -> Bool {
        func bare(_ host: String?) -> String {
            let host = host?.lowercased() ?? ""
            return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        }
        let a = bare(lhs), b = bare(rhs)
        guard !a.isEmpty, !b.isEmpty else { return false }
        return a == b || a.hasSuffix(".\(b)") || b.hasSuffix(".\(a)")
    }

}

// MARK: - WKUIDelegate
extension PageSession: WKUIDelegate {
    public func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        guard let delegate = controller?.sessionDelegate, !isQuiet else { return nil }
        let url = navigationAction.request.url
        if url?.scheme?.lowercased() == NookURLCommand.scheme { return nil }
        // Extensions manage their own auth flows, and never get Peek.
        let sourceScheme = navigationAction.sourceFrame.request.url?.scheme?.lowercased() ?? ""
        let isFromExtension = sourceScheme == "webkit-extension" || sourceScheme == "safari-web-extension"

        // The view WebKit would make for this popup carries the extension's configuration, which
        // is for its own pages. A web link out of an extension page opens as an ordinary tab.
        if viewExtensionOrigin != nil, let url, Self.extensionOrigin(of: url) == nil {
            openInNewTab(url, foreground: true)
            return nil
        }

        // WebKit's configuration shares the opener's userContentController. Handlers are keyed
        // by name, so registering the popup's on it would reroute the opener's messages to the
        // popup, and closing the popup would strip them from the opener. Give the popup its own
        // controller; WebKit only requires the configuration's related web view to match.
        func popupConfiguration() -> WKWebViewConfiguration {
            configuration.userContentController = BrowserConfiguration.shared.freshUserContentController()
            return configuration
        }

        // A sign-in popup shows in a mini window as a real popup, so `window.opener` carries the
        // result back to this page the way the site expects.
        // An agent page's popups, sign-in ones too, open as tabs in the Agent space (adoptPopup).
        if !isFromExtension, !isAgentPage, let url, isLikelyOAuthOrExternalWindow(url: url, windowFeatures: windowFeatures) {
            guard let popup = controller?.openDetachedPopup(configuration: popupConfiguration(), url: url, opener: self)
            else { return nil }
            delegate.presentPopupWindow(popup)
            return popup.webView
        }

        // Peek and mini window pages follow the link in place rather than open a tab behind them.
        if isDetached {
            // Only web addresses: a page must not get a file or app URL loaded on its behalf.
            if let scheme = url?.scheme?.lowercased(), scheme == "http" || scheme == "https" {
                webView.load(navigationAction.request)
            }
            return nil
        }

        if !isFromExtension, let url, shouldRedirectToPeek(url: url) {
            // Trigger Peek after returning control to WebKit to avoid runloop-mode issues
            RunLoop.current.perform { [weak self] in
                guard let self else { return }
                self.controller?.sessionDelegate?.presentPeek(url: url, from: self)
            }
            return nil
        }

        guard let newWebView = controller?.webViews?.makeWebView(configuration: popupConfiguration()) else { return nil }

        // A session owns the popup's view; a private page's popup stays in its private window.
        guard let controller,
              controller.adoptPopup(
                webView: newWebView,
                url: navigationAction.request.url,
                opener: self) != nil
        else { return nil }

        return newWebView
    }

    // MARK: - OAuth Helpers

    /// Checks if a URL indicates OAuth completion and handles the flow
    func checkOAuthCompletion(url: URL) {
        guard isOAuthFlow, let parentItemID = oauthParentItemID else { return }
        
        let urlString = url.absoluteString.lowercased()
        let host = url.host?.lowercased() ?? ""
        
        // Check for OAuth success indicators
        let successIndicators = ["code=", "access_token=", "id_token=", "oauth_token=",
                                "oauth_verifier=", "session_state=", "samlresponse="]
        
        // Check for OAuth error indicators
        let errorIndicators = ["error=", "access_denied", "invalid_request", "denied"]
        
        let isSuccess = successIndicators.contains { urlString.contains($0) }
        let isError = errorIndicators.contains { urlString.contains($0) }
        
        // Check if this is a redirect back to the original domain (not the OAuth provider)
        if let providerHost = oauthProviderHost, !host.contains(providerHost),
           (isSuccess || isError || !OAuthDetector.isLikelyOAuthURL(url)) {
            
            
            // Reselect and reload the opener, then close this sign-in page.
            DispatchQueue.main.async { [weak self] in
                guard let self, let controller = self.controller,
                      let parent = controller.session(for: parentItemID) else { return }
                if let window = controller.window(for: parent) {
                    controller.select(parentItemID, in: window)
                }
                parent.activeWebView.reload()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self else { return }
                self.controller?.close(self.itemID, archive: false)
            }
        }
    }

    /// Counts a dialog. From the second one since the last main-frame commit the presenter offers
    /// to stop them, so `while(1) alert()` cannot hold the window.
    func nextDialogSuppressor() -> (() -> Void)? {
        jsDialogCount += 1
        guard jsDialogCount > 1 else { return nil }
        return { [weak self] in self?.jsDialogsSuppressed = true }
    }

    public func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        // An agent page's dialogs answer at once: a sheet would cover the person's window and
        // hold the agent's next call until it times out.
        guard !jsDialogsSuppressed, !isAgentPage, let alerts = controller?.alerts else { return completionHandler() }
        alerts.presentAlert(
            message: message, host: frame.securityOrigin.host, over: webView,
            onSuppress: nextDialogSuppressor(), completion: completionHandler)
    }

    public func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        guard !jsDialogsSuppressed, !isAgentPage, let alerts = controller?.alerts else { return completionHandler(false) }
        alerts.presentConfirm(
            message: message, host: frame.securityOrigin.host, over: webView,
            onSuppress: nextDialogSuppressor(), completion: completionHandler)
    }

    public func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (String?) -> Void
    ) {
        guard !jsDialogsSuppressed, !isAgentPage, let alerts = controller?.alerts else { return completionHandler(nil) }
        alerts.presentPrompt(
            prompt: prompt, defaultText: defaultText, host: frame.securityOrigin.host, over: webView,
            onSuppress: nextDialogSuppressor(), completion: completionHandler)
    }

    /// `window.close()`. A popup that finished (a sign-in window) closes itself: Peek and mini
    /// windows through `onClose`, and a tab only when a page opened it. WebKit also reports this
    /// for a tab the person opened that has no history yet, and that tab stays.
    public func webViewDidClose(_ webView: WKWebView) {
        if let onClose { return onClose() }
        if let close = closeAskedByPerson {
            // The person closed this tab and the page had nothing unsaved, or they chose Close.
            closeAskedByPerson = nil
            // After WebKit's callback returns, so the view is not torn down inside it.
            DispatchQueue.main.async { close() }
            return
        }
        guard openedByScript, !isDetached, webView === primaryWebView else { return }
        // After WebKit's callback returns, so the view is not torn down inside it.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.openedByScript, !self.isDetached else { return }
            self.controller?.close(self.itemID, archive: false)
        }
    }

    // MARK: - Leaving a Page with Unsaved Work

    /// A page with a `beforeunload` handler is about to be left (a link, Reload, a typed address).
    /// True leaves. The question is Semperine's own fixed wording and the page's message is never
    /// shown, so a page cannot write its own text into the sheet. When nobody can be asked the
    /// answer is to leave: a page must not be able to hold the person on it. WebKit only asks
    /// for a page the person has interacted with.
    @objc(_webView:runBeforeUnloadConfirmPanelWithMessage:initiatedByFrame:completionHandler:)
    func webView(
        _ webView: WKWebView,
        runBeforeUnloadConfirmPanelWithMessage message: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        // Nobody watches an agent or reader page, and a view in no window has no sheet to show.
        let alerts = controller?.alerts
        let canPrompt = !isAgentPage && !isQuiet && alerts != nil && webView.window != nil
        guard let alerts, SecurityRules.asksBeforeLeavingPage(
            canPrompt: canPrompt, dialogsSuppressed: jsDialogsSuppressed,
            secondsSinceStay: stayedOnPageAt.map { Date().timeIntervalSince($0) })
        else { return completionHandler(true) }
        let closing = closeAskedByPerson != nil
        alerts.presentQuestion(
            closing ? "Close this tab?" : "Leave this page?", detail: "Changes you made may not be saved.",
            allowTitle: closing ? "Close" : "Leave", denyTitle: "Stay", over: webView
        ) { [weak self] leave in
            if !leave {
                self?.stayedOnPageAt = Date()
                self?.closeAskedByPerson = nil
            }
            completionHandler(leave)
        }
    }

    /// The person is closing this tab. True when the page was asked about unsaved work first:
    /// `close` then runs from `webViewDidClose`, at once when it has nothing unsaved and after the
    /// "Close this tab?" answer when it does. False when the caller should close it now: nobody
    /// could be asked, or WebKit says the page can close without asking. WebKit closes the page
    /// itself when its process does not answer, so a frozen page cannot refuse to close.
    func asksPageBeforeClosing(then close: @escaping () -> Void) -> Bool {
        guard !isAgentPage, !isDetached, closeAskedByPerson == nil, loadError == nil,
              let view = primaryWebView, view.window != nil
        else { return false }
        let selector = NSSelectorFromString("_tryClose")
        guard view.responds(to: selector) else { return false }
        typealias TryClose = @convention(c) (AnyObject, Selector) -> Bool
        let tryClose = unsafeBitCast(view.method(for: selector), to: TryClose.self)
        // Set first: a page with nothing unsaved can report back before this returns.
        closeAskedByPerson = close
        if tryClose(view, selector) {
            closeAskedByPerson = nil
            return false
        }
        return true
    }

    // MARK: - File Upload Support
    // The Mac only. On the phone WebKit's own picker (Photo Library, Take Photo or Video, Choose
    // File), as in Safari, comes up only while this method is missing: from iOS 18.4 WebKit
    // calls it when present, and the phone's presenter answered nil, so every upload was
    // cancelled (2026-12-15).
    #if os(macOS)
    public func webView(
        _ webView: WKWebView,
        runOpenPanelWith parameters: WKOpenPanelParameters,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping ([URL]?) -> Void
    ) {

        guard !isAgentPage, let alerts = controller?.alerts else { return completionHandler(nil) }
        alerts.presentOpenPanel(
            allowsMultipleSelection: parameters.allowsMultipleSelection,
            allowsDirectories: parameters.allowsDirectories,
            allowedContentTypes: parameters.nookAcceptedContentTypes,
            over: webView,
            completion: completionHandler)
    }
    #endif

    // MARK: - Full-Screen Video Support
    public func webView(
        _ webView: WKWebView,
        enterFullScreenForVideoWith completionHandler: @escaping (Bool, Error?) -> Void
    ) {

        guard !isAgentPage, controller?.sessionDelegate?.toggleFullScreen(for: webView) == true else {
            completionHandler(
                false,
                NSError(
                    domain: "PageSession", code: -1,
                    userInfo: [NSLocalizedDescriptionKey: "No window available for full-screen"]))
            return
        }
        // Call completion handler immediately - WebKit will handle the actual full-screen transition
        completionHandler(true, nil)
    }

    public func webView(
        _ webView: WKWebView,
        exitFullScreenWith completionHandler: @escaping (Bool, Error?) -> Void
    ) {

        guard controller?.sessionDelegate?.toggleFullScreen(for: webView) == true else {
            completionHandler(
                false,
                NSError(
                    domain: "PageSession", code: -1,
                    userInfo: [
                        NSLocalizedDescriptionKey: "No window available for exiting full-screen"
                    ]))
            return
        }
        // Call completion handler immediately - WebKit will handle the actual full-screen transition
        completionHandler(true, nil)
    }

    // MARK: - Media Capture Authorization

    /// Handle requests for camera/microphone capture authorization.
    /// The name and argument order must match WKUIDelegate exactly: under any other spelling
    /// WebKit never calls this and hands the page the camera and microphone with no prompt.
    public func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void
    ) {
        // A reader page is one nobody sees. It gets no camera or microphone, whatever the person
        // allowed the same site in a tab.
        if isQuiet { return decisionHandler(.deny) }

        // A stored answer for this host short-circuits the prompt; otherwise WebKit asks, and a
        // page never gets capture on its own say-so.
        let needed: [SitePermission]
        switch type {
        case .camera: needed = [.camera]
        case .microphone: needed = [.microphone]
        case .cameraAndMicrophone: needed = [.camera, .microphone]
        @unknown default: needed = [.camera, .microphone]
        }
        guard let settings = controller?.settings else {
            decisionHandler(.prompt)
            return
        }
        let policies = needed.map { settings.permission($0, for: origin.host) }
        // A combined request needs every part allowed, and one block denies the whole thing.
        // No capture prompt for an agent page: nobody may be watching it.
        if policies.contains(.block) || (isAgentPage && !policies.allSatisfy({ $0 == .allow })) {
            decisionHandler(.deny)
        } else if policies.allSatisfy({ $0 == .allow }),
                  SecurityRules.storedCaptureGrantApplies(
                    originScheme: origin.protocol, originHost: origin.host, originPort: origin.port,
                    isMainFrame: frame.isMainFrame, pageHost: webView.url?.host) {
            // Allow is for the site itself. The same site embedded in another site's page asks.
            decisionHandler(.grant)
        } else {
            decisionHandler(.prompt)
        }
    }
}

private extension WKOpenPanelParameters {
    /// The file types the input's `accept` attribute names, for the panel to offer. WebKit keeps
    /// the list private (`_acceptedMIMETypes`, `_acceptedFileExtensions`). Empty means any file:
    /// when there is no list, the call is missing, or one entry names a type this Mac does not
    /// know, since a partial filter would hide files the page does accept.
    var nookAcceptedContentTypes: [UTType] {
        func strings(_ name: String) -> [String] {
            let selector = NSSelectorFromString(name)
            guard responds(to: selector) else { return [] }
            return perform(selector)?.takeUnretainedValue() as? [String] ?? []
        }
        var types: [UTType] = []
        for mime in strings("_acceptedMIMETypes") {
            switch mime.lowercased() {
            case "image/*": types.append(.image)
            case "audio/*": types.append(.audio)
            case "video/*": types.append(.movie)
            case "text/*": types.append(.text)
            default:
                // An unknown MIME type comes back as a made-up type that matches no file.
                guard let type = UTType(mimeType: mime), !type.isDynamic else { return [] }
                types.append(type)
            }
        }
        for name in strings("_acceptedFileExtensions") {
            let bare = name.hasPrefix(".") ? String(name.dropFirst()) : name
            guard !bare.isEmpty, let type = UTType(filenameExtension: bare) else { return [] }
            types.append(type)
        }
        return types
    }
}
