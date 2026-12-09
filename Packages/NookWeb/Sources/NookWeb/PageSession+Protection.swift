// Licensed under GPL-3.0. See LICENSE.
//
//  PageSession+Protection.swift
//  Nook
//

import WebKit
import NookSettings

extension PageSession {
    /// Enhanced fingerprinting protection unless it was turned off for the current site.
    public var usesEnhancedFingerprintingProtection: Bool {
        enhancedFingerprintingProtectionOffHost == nil && enhancedFingerprintingProtectionApplies
    }

    public var enhancedFingerprintingProtectionApplies: Bool {
        controller?.settings.enhancedFingerprintingProtection.applies(inPrivateWindow: isPrivate) == true
    }

    public var removesTrackingFromLinks: Bool {
        controller?.settings.removeTrackingFromLinks.applies(inPrivateWindow: isPrivate) == true
    }

    /// A link from this page as it should leave the app, tracking parameters removed.
    public func linkForSharing(_ link: URL) -> URL {
        controller?.blocker.cleanedForSharing(link) ?? link
    }

    /// The page's address as it should leave the app, tracking parameters removed.
    public var addressForSharing: URL { linkForSharing(url) }

    public func reloadWithoutEnhancedFingerprintingProtection() {
        enhancedFingerprintingProtectionOffHost = url.host
        refresh()
    }

    public func reloadWithEnhancedFingerprintingProtection() {
        enhancedFingerprintingProtectionOffHost = nil
        refresh()
    }

    /// The phone's one per-site switch, Protections Here, is the blocker's allowlist: a site on it
    /// also loses fingerprinting protection and link filtering, so one tap is the way out for a
    /// site that breaks. The Mac keeps a row for each in Site Controls. Private tabs always protect.
    private func protectionsTurnedOff(for url: URL) -> Bool {
        #if os(iOS)
        !isPrivate && controller?.blocker.isDomainAllowed(url.host) == true
        #else
        false
        #endif
    }

    func applyProtection(to preferences: WKWebpagePreferences, for url: URL) {
        guard let settings = controller?.settings else { return }
        if let host = enhancedFingerprintingProtectionOffHost, host != url.host { enhancedFingerprintingProtectionOffHost = nil }
        let offHere = protectionsTurnedOff(for: url)
        preferences.setAdvancedPrivacyProtections(
            enhancedFingerprinting: usesEnhancedFingerprintingProtection && !offHere,
            linkFiltering: removesTrackingFromLinks && !offHere
        )
        // Global Privacy Control: the Sec-GPC header and navigator.globalPrivacyControl, the
        // legal "do not sell or share" signal. Always on, private or not, with no setting: it
        // asks sites for nothing but restraint and breaks nothing. Public in WebKit since 27.
        if #available(iOS 27.0, macOS 27.0, *) { preferences.globalPrivacyControlEnabled = true }
        // Lockdown Here: WebKit's Lockdown restrictions for this site's pages only, the rest of the
        // web unchanged. Set per main-frame navigation; subframes and windows it opens inherit
        // it. Set both ways, or a reload after turning it off keeps the locked-down process.
        // `.none` cannot loosen the system's own Lockdown Mode (WebKit ignores it then); the
        // older switch is never set to false, which would.
        let lockedDown = settings.lockdown(for: url.host)
        if #available(iOS 26.4, macOS 26.4, *) {
            preferences.securityRestrictionMode = lockedDown ? .lockdown : .none
        } else if lockedDown {
            preferences.isLockdownModeEnabled = true
        }
        // A site with no Auto-Play choice keeps the configuration's rule, which limits nothing.
        if let policy = settings.autoplay(for: url.host).webKitPolicy { preferences.setAutoplayPolicy(policy) }
        // Windows nobody clicked for stay blocked (the configuration's rule) unless the person
        // stored Allow for this site, and never for a page nobody is watching. Set on every
        // navigation, so the allowance ends when the tab leaves the site.
        let storedAllow = url.host.map { settings.permission(.popups, for: $0) == .allow } ?? false
        preferences.setAllowsPopUpsWithoutClick(
            !isAgentPage && !isQuiet && SecurityRules.storedPopupAllowApplies(pageURL: url, storedAllow: storedAllow))
        // WebKit loads a blank page instead of its warning for loopback and private addresses.
        preferences.preferredHTTPSNavigationPolicy = settings.warnBeforeHTTP && !DevHosts.isDevHost(url)
            ? .userMediatedFallbackToHTTP
            : .automaticFallbackToHTTP
    }
}

extension SiteAutoplay {
    /// `_WKWebsiteAutoplayPolicy`: 2 lets only silent media start, 3 lets none.
    fileprivate var webKitPolicy: Int? {
        switch self {
        case .allowAll: return nil
        case .stopMediaWithSound: return 2
        case .never: return 3
        }
    }
}

extension WKWebpagePreferences {
    fileprivate func setAutoplayPolicy(_ policy: Int) {
        let setter = NSSelectorFromString("_setAutoplayPolicy:")
        guard responds(to: setter) else { return }
        typealias Setter = @convention(c) (AnyObject, Selector, Int) -> Void
        unsafeBitCast(method(for: setter), to: Setter.self)(self, setter, policy)
    }

    /// `_WKWebsitePopUpPolicy`: 0 follows the configuration, which blocks, and 1 allows. Never 2
    /// (block), which would also stop the windows a click opens. Without the setter nothing is
    /// allowed.
    fileprivate func setAllowsPopUpsWithoutClick(_ allows: Bool) {
        let setter = NSSelectorFromString("_setPopUpPolicy:")
        guard responds(to: setter) else { return }
        typealias Setter = @convention(c) (AnyObject, Selector, Int) -> Void
        unsafeBitCast(method(for: setter), to: Setter.self)(self, setter, allows ? 1 : 0)
    }

    /// Safari's Advanced Tracking and Fingerprinting Protection, in two parts. WebKit names the
    /// option bits after unrelated features: `EnhancedTelemetry` is enhanced fingerprinting protection,
    /// `RequestValidation` enhanced network privacy and `SanitizeLookalikeCharacters` link filtering.
    fileprivate func setAdvancedPrivacyProtections(enhancedFingerprinting: Bool, linkFiltering: Bool) {
        let getter = NSSelectorFromString("_networkConnectionIntegrityPolicy")
        let setter = NSSelectorFromString("_setNetworkConnectionIntegrityPolicy:")
        guard responds(to: getter), responds(to: setter) else { return }
        let baseline: UInt = 1 << 0
        let enhancedTelemetry: UInt = 1 << 6
        let requestValidation: UInt = 1 << 7
        let sanitizeLookalikeCharacters: UInt = 1 << 8
        let enhancedFingerprintingBits = baseline | enhancedTelemetry | requestValidation

        typealias Getter = @convention(c) (AnyObject, Selector) -> UInt
        typealias Setter = @convention(c) (AnyObject, Selector, UInt) -> Void
        var policy = unsafeBitCast(method(for: getter), to: Getter.self)(self, getter)
        policy &= ~(enhancedFingerprintingBits | sanitizeLookalikeCharacters)
        if enhancedFingerprinting { policy |= enhancedFingerprintingBits }
        if linkFiltering { policy |= sanitizeLookalikeCharacters }
        unsafeBitCast(method(for: setter), to: Setter.self)(self, setter, policy)
    }
}
