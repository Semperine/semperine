// Licensed under GPL-3.0. See LICENSE.
//
//  SecurityRules.swift
//  Nook
//
//  The yes-or-no decisions that keep a page inside its own origin, kept free of WebKit so each
//  one has a check in Checks/SecurityRulesCheck.swift.
//

import Foundation

public enum SecurityRules {
    /// A link a page offers (context menu, popup, a detached page following a new window) may
    /// open web addresses only: never a file, a script, or another app's scheme.
    public static func isWebLink(_ url: URL?) -> Bool {
        guard let scheme = url?.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }

    /// Whether a stored "Allow" for camera or microphone answers this request without asking.
    /// Only for the site itself over https on the standard port: the same host over http, on
    /// another port, or framed inside a different site's page asks again.
    public static func storedCaptureGrantApplies(
        originScheme: String, originHost: String, originPort: Int, isMainFrame: Bool, pageHost: String?
    ) -> Bool {
        guard originScheme.lowercased() == "https", originPort == 0 || originPort == 443, !originHost.isEmpty
        else { return false }
        return isMainFrame || pageHost?.lowercased() == originHost.lowercased()
    }

    public enum LocationDecision: Equatable, Sendable { case deny, ask, grant }

    /// What a page asking for the person's location gets.
    ///
    /// Never a page over plain http (this Mac's own loopback addresses aside, for development),
    /// and never a frame from a different host than the page around it: the prompt names one
    /// site, and that site must be the one in the address bar. A stored Block always denies. A
    /// stored Allow grants only where a camera grant would (https, standard port). Otherwise the
    /// answer already given on this page stands, and failing that the person is asked, or the
    /// request is denied when there is nobody to ask.
    public static func locationDecision(
        originScheme: String, originHost: String, originPort: Int, isMainFrame: Bool, pageHost: String?,
        stored: Bool?, answeredThisPage: Bool?, canPrompt: Bool
    ) -> LocationDecision {
        let scheme = originScheme.lowercased(), host = originHost.lowercased()
        let loopback = host == "localhost" || host == "127.0.0.1" || host == "[::1]" || host == "::1"
        guard !host.isEmpty, scheme == "https" || (scheme == "http" && loopback),
              isMainFrame || pageHost?.lowercased() == host
        else { return .deny }
        if stored == false { return .deny }
        if stored == true, storedCaptureGrantApplies(
            originScheme: originScheme, originHost: originHost, originPort: originPort,
            isMainFrame: isMainFrame, pageHost: pageHost) { return .grant }
        if let answeredThisPage { return answeredThisPage ? .grant : .deny }
        return canPrompt ? .ask : .deny
    }

    /// Whether an answer to the location prompt may be kept for the site. Stored answers are per
    /// host, so only the origin a stored Allow would later apply to can keep one.
    public static func locationAnswerMayBeStored(originScheme: String, originPort: Int, isPrivate: Bool) -> Bool {
        !isPrivate && originScheme.lowercased() == "https" && (originPort == 0 || originPort == 443)
    }

    /// Whether a stored Pop-up Windows "Allow" lets the page at `pageURL` open windows nobody
    /// clicked for. Only an https page on the standard port, the origin the site settings name:
    /// the same host over http or on another port stays blocked, as does every page with no
    /// stored Allow. Windows opened by a click never come through here.
    public static func storedPopupAllowApplies(pageURL: URL?, storedAllow: Bool) -> Bool {
        guard storedAllow, let pageURL, pageURL.scheme?.lowercased() == "https",
              let host = pageURL.host, !host.isEmpty
        else { return false }
        return pageURL.port == nil || pageURL.port == 443
    }

    /// Whether to ask "Leave this page?" when a page with unsaved work is being left. False means
    /// leave without asking, never stay: a page must not be able to hold the person on it. So
    /// there is no question when nobody can be asked, when the person silenced this page's
    /// dialogs, or when they chose to stay a moment ago and the page is being left again already,
    /// which is a page reloading itself in a loop rather than a person changing their mind.
    public static func asksBeforeLeavingPage(canPrompt: Bool, dialogsSuppressed: Bool, secondsSinceStay: TimeInterval?) -> Bool {
        guard canPrompt, !dialogsSuppressed else { return false }
        if let secondsSinceStay, secondsSinceStay < 2 { return false }
        return true
    }

    /// Whether a password challenge from `scheme://host:port` comes from the page at `url`.
    /// A port of 0 means the scheme's own.
    public static func challenge(scheme: String?, host: String, port: Int, isFromPageAt url: URL?) -> Bool {
        guard let url, let pageScheme = url.scheme?.lowercased(), pageScheme == "http" || pageScheme == "https",
              let pageHost = url.host?.lowercased(), !pageHost.isEmpty, pageHost == host.lowercased(),
              pageScheme == scheme?.lowercased()
        else { return false }
        let standard = pageScheme == "https" ? 443 : 80
        return (url.port ?? standard) == (port == 0 ? standard : port)
    }

    /// A download counts as clicked only for a real click or form: WebKit's gesture flag is also
    /// set for a script that changes `location` soon after load.
    public static func isClickedNavigation(userInitiated: Bool, isLinkOrForm: Bool) -> Bool {
        userInitiated && isLinkOrForm
    }
}
