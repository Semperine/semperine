// Licensed under GPL-3.0. See LICENSE.
//
//  PageSession+Location+macOS.swift
//  NookWeb
//
//  A page asking where the person is. WebKit denies every request on macOS unless the UI
//  delegate answers, so this fails closed: without it sites get no location.
//

#if os(macOS)
import AppKit
import NookSettings
import WebKit

extension PageSession {
    /// The name and argument order must match WKUIDelegate exactly, as for capture: under any
    /// other spelling WebKit never calls this, and then denies.
    public func webView(
        _ webView: WKWebView,
        requestGeolocationPermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void
    ) {
        decideLocation(for: origin, frame: frame, in: webView) { decisionHandler($0 ? .grant : .deny) }
    }

    private func decideLocation(
        for origin: WKSecurityOrigin, frame: WKFrameInfo, in webView: WKWebView,
        answer: @escaping @MainActor (Bool) -> Void
    ) {
        // A reader page is one nobody sees, and without settings there is no stored Block to honour.
        guard !isQuiet, let controller else { return answer(false) }
        let settings = controller.settings
        let key = "\(origin.protocol.lowercased())://\(origin.host.lowercased()):\(origin.port)"
        let stored: Bool? = switch settings.permission(.location, for: origin.host) {
        case .allow: true
        case .block: false
        case .ask: nil
        }
        // Nobody may be watching an agent page, and a page in no window has no sheet to show.
        let presenter = controller.alerts
        let decision = SecurityRules.locationDecision(
            originScheme: origin.protocol, originHost: origin.host, originPort: origin.port,
            isMainFrame: frame.isMainFrame, pageHost: webView.url?.host,
            stored: stored, answeredThisPage: locationAnswersThisPage[key],
            canPrompt: !isAgentPage && presenter != nil && webView.window != nil)
        switch decision {
        case .deny: answer(false)
        case .grant: answer(true)
        case .ask:
            let standardPort = origin.port == 0 || origin.port == 443 || origin.port == 80
            let shownHost = standardPort ? origin.host : "\(origin.host):\(origin.port)"
            let mayStore = SecurityRules.locationAnswerMayBeStored(
                originScheme: origin.protocol, originPort: origin.port, isPrivate: isPrivate)
            let host = origin.host
            presenter?.presentLocationRequest(host: shownHost, offerRemember: mayStore, over: webView) {
                [weak self] allowed, remember in
                self?.locationAnswersThisPage[key] = allowed
                if remember, mayStore { settings.setPermission(.location, to: allowed ? .allow : .block, for: host) }
                answer(allowed)
            }
        }
    }
}
#endif
