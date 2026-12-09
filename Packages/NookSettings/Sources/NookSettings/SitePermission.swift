// Licensed under GPL-3.0. See LICENSE.
//
//  SitePermission.swift
//  Nook
//
//  Created by Bain Gurley on 21/09/2026.
//

import Foundation

/// A capability a page can ask for and Nook can answer without prompting.
///
/// Camera and microphone go through WebKit's `requestMediaCaptureAuthorization`. Location goes
/// through the geolocation delegate in `PageSession+Location+macOS.swift`, where `.ask` means
/// Semperine's own prompt. Web notifications have no per-origin delegate on macOS, so there is
/// nothing to store an answer for; that stays app-level and the menu says so.
///
/// Pop-up windows are the ones a page opens with no click. Nothing prompts for them, so only
/// `.allow` means anything: `.ask` and `.block` both leave them blocked, which is the default.
public enum SitePermission: String, Codable, CaseIterable, Sendable {
    case camera
    case microphone
    case location
    case popups

    public var label: String {
        switch self {
        case .camera: return "Camera"
        case .microphone: return "Microphone"
        case .location: return "Location"
        case .popups: return "Pop-up Windows"
        }
    }
}

/// What to do when a site asks. `.ask` means prompt, which is WebKit's own behaviour.
public enum SitePermissionPolicy: String, Codable, CaseIterable, Sendable {
    case ask
    case allow
    case block

    public var label: String {
        switch self {
        case .ask: return "Ask"
        case .allow: return "Allow"
        case .block: return "Block"
        }
    }
}

/// Safari's three Auto-Play choices for a site. `.allowAll` is what a site with no choice gets.
public enum SiteAutoplay: String, Codable, CaseIterable, Sendable {
    case allowAll
    case stopMediaWithSound
    case never

    public var label: String {
        switch self {
        case .allowAll: return "Allow All Auto-Play"
        case .stopMediaWithSound: return "Stop Media with Sound"
        case .never: return "Never Auto-Play"
        }
    }
}

/// One site's stored answers, keyed by host. Hosts are stored lowercased with `www.` dropped so
/// `www.example.com` and `example.com` share one decision.
public struct SitePermissionRecord: Codable, Equatable, Sendable {
    public var host: String
    public var policies: [SitePermission: SitePermissionPolicy]
    /// Nil is `.allowAll`. An older build ignores this and the next field, and drops them on save.
    public var autoplay: SiteAutoplay?
    /// Whether leaving a tab moves its playing video to the sidebar. Nil follows Settings.
    public var autoPictureInPicture: Bool?
    /// Lockdown for this site: Apple's strictest web content rules (no JIT, no web fonts, fewer
    /// web APIs) on every page of it, in a WebContent process of its own. Nil is off.
    public var lockdown: Bool?

    public init(host: String, policies: [SitePermission: SitePermissionPolicy] = [:]) {
        self.host = host
        self.policies = policies
    }

    public var isEmpty: Bool { policies.isEmpty && autoplay == nil && autoPictureInPicture == nil && lockdown == nil }

    /// The canonical key for a host, so one site has one record.
    public static func key(for host: String) -> String {
        let lower = host.lowercased()
        return lower.hasPrefix("www.") ? String(lower.dropFirst(4)) : lower
    }
}

extension Dictionary where Key == String, Value == SitePermissionRecord {
    public func autoplay(for host: String?) -> SiteAutoplay {
        host.flatMap { self[SitePermissionRecord.key(for: $0)]?.autoplay } ?? .allowAll
    }

    public func lockdown(for host: String?) -> Bool {
        host.flatMap { self[SitePermissionRecord.key(for: $0)]?.lockdown } ?? false
    }

    /// The site's own choice, else `fallback`, the switch in Settings.
    public func autoPictureInPicture(for host: String?, fallback: Bool) -> Bool {
        host.flatMap { self[SitePermissionRecord.key(for: $0)]?.autoPictureInPicture } ?? fallback
    }

    /// Changes one site's record, and drops it once it holds nothing so the store does not grow forever.
    public mutating func update(_ host: String, _ change: (inout SitePermissionRecord) -> Void) {
        let key = SitePermissionRecord.key(for: host)
        var record = self[key] ?? SitePermissionRecord(host: key)
        change(&record)
        self[key] = record.isEmpty ? nil : record
    }
}
