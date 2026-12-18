// Licensed under GPL-3.0. See LICENSE.
//
//  NookSettingsService.swift
//  Nook
//
//  Created by Maciek Bagiński on 03/08/2025.
//  Updated by Aether Aurelia on 15/11/2025.
//

import Foundation
import Observation


@MainActor
@Observable
public final class NookSettingsService {
    private let userDefaults = UserDefaults.standard
    private let searchEngineKey = "settings.searchEngine"
    private let tabUnloadTimeoutKey = "settings.tabUnloadTimeout"
    private let tabManagementModeKey = "settings.tabManagementMode"
    private let startupLoadModeKey = "settings.startupLoadMode"
    private let enhancedFingerprintingProtectionKey = "settings.enhancedFingerprintingProtection"
    private let removeTrackingFromLinksKey = "settings.removeTrackingFromLinks"
    private let warnBeforeHTTPKey = "settings.warnBeforeHTTP"
    private let adBlockerEnabledKey = "settings.adBlockerEnabled"
    private let adBlockerWhitelistKey = "settings.adBlockerWhitelist"
    private let adBlockerLastUpdateKey = "settings.adBlockerLastUpdate"
    private let debugToggleUpdateNotificationKey = "settings.debugToggleUpdateNotification"
    private let lastSeenVersionKey = "settings.lastSeenVersion"
    private let askBeforeQuitKey = "settings.askBeforeQuit"
    private let allowNookURLsKey = "settings.allowNookURLs"
    private let sidebarPositionKey = "settings.sidebarPosition"
    private let topBarAddressViewKey = "settings.topBarAddressView"

    private let developerModeKey = "settings.developerMode"
    private let showLinkStatusBarKey = "settings.showLinkStatusBar"
    private let favoritePreviewsKey = "settings.favoritePreviews"
    private let archiveAfterKey = "settings.archiveAfter"
    private let themeTranslucencyKey = "settings.themeTranslucency"
    private let searchPageTextInHistoryKey = "settings.searchPageTextInHistory"
    private let searchSuggestionsKey = "settings.searchSuggestions"
    private let translateAutomaticallyKey = "settings.translateAutomatically"
    private let hideWebContentBorderKey = "settings.hideWebContentBorder"
    private let siteSearchEntriesKey = "settings.siteSearchEntries"
    private let didFinishOnboardingKey = "settings.didFinishOnboarding"
    private let tabLayoutKey = "settings.tabLayout"
    private let customSearchEnginesKey = "settings.customSearchEngines"
    private let appearanceModeKey = "settings.appearanceMode"
    private let pinnedExtensionIDsKey = "settings.pinnedExtensionIDs"
    private let developerSitesKey = "settings.developerSites"
    private let didImportFromArcKey = "settings.didImportFromArc"
    private let linkPreviewsKey = "settings.linkPreviews"
    private let lookupEnabledKey = "settings.lookupEnabled"
    private let syncEnabledKey = "settings.syncEnabled"
    private let syncOfferShownKey = "settings.syncOfferShown"
    private let syncDeviceIDKey = "settings.syncDeviceID"
    private let autoPictureInPictureKey = "settings.autoPictureInPicture"
    private let nestTabsFromLinksKey = "settings.nestTabsFromLinks"
    private let externalLinksInMiniWindowKey = "settings.externalLinksInMiniWindow"
    private let extensionSetsKey = "settings.extensionSets"
    private let sitePermissionsKey = "settings.sitePermissions"
    /// Public so the download code can read the choice at the moment a download picks its
    /// destination, without holding a reference to this service.
    public static let askWhereToSaveDownloadsKey = "settings.askWhereToSaveDownloads"

    public var searchEngineId: String {
        didSet {
            userDefaults.set(searchEngineId, forKey: searchEngineKey)
        }
    }

    public var customSearchEngines: [CustomSearchEngine] {
        didSet {
            if let data = try? JSONEncoder().encode(customSearchEngines) {
                userDefaults.set(data, forKey: customSearchEnginesKey)
            }
        }
    }

    /// Stored per-site choices (camera, microphone, Auto-Play, sidebar video), keyed by `SitePermissionRecord.key(for:)`.
    public var sitePermissions: [String: SitePermissionRecord] = [:] {
        didSet {
            if let data = try? JSONEncoder().encode(sitePermissions) {
                userDefaults.set(data, forKey: sitePermissionsKey)
            }
        }
    }

    /// The stored answer for `host`, or `.ask` when the site has none.
    public func permission(_ permission: SitePermission, for host: String) -> SitePermissionPolicy {
        sitePermissions[SitePermissionRecord.key(for: host)]?.policies[permission] ?? .ask
    }

    public func setPermission(_ permission: SitePermission, to policy: SitePermissionPolicy, for host: String) {
        sitePermissions.update(host) { $0.policies[permission] = policy == .ask ? nil : policy }
    }

    public func autoplay(for host: String?) -> SiteAutoplay { sitePermissions.autoplay(for: host) }

    public func setAutoplay(_ choice: SiteAutoplay, for host: String) {
        sitePermissions.update(host) { $0.autoplay = choice == .allowAll ? nil : choice }
    }

    /// Whether leaving a tab on `host` moves its playing video to the sidebar.
    public func autoPictureInPicture(for host: String?) -> Bool {
        sitePermissions.autoPictureInPicture(for: host, fallback: autoPictureInPicture)
    }

    /// Kept only while it differs from the switch in Settings, so the site follows that again.
    public func setAutoPictureInPicture(_ on: Bool, for host: String) {
        sitePermissions.update(host) { $0.autoPictureInPicture = on == autoPictureInPicture ? nil : on }
    }

    /// Whether `host` opens under Lockdown (`SitePermissionRecord.lockdown`).
    public func lockdown(for host: String?) -> Bool { sitePermissions.lockdown(for: host) }

    public func setLockdown(_ on: Bool, for host: String) {
        sitePermissions.update(host) { $0.lockdown = on ? true : nil }
    }

    public var externalLinksInMiniWindow: Bool {
        didSet {
            userDefaults.set(externalLinksInMiniWindow, forKey: externalLinksInMiniWindowKey)
        }
    }

    /// Which extension set each profile runs; see `ExtensionSets`.
    public var extensionSets = ExtensionSets() {
        didSet {
            if let data = try? JSONEncoder().encode(extensionSets) {
                userDefaults.set(data, forKey: extensionSetsKey)
            }
        }
    }

    /// Resolves the current `searchEngineId` to a query template string.
    /// Checks built-in `SearchProvider` cases first, then custom engines.
    public var resolvedSearchEngineTemplate: String {
        if let provider = SearchProvider(rawValue: searchEngineId) {
            return provider.queryTemplate
        }
        if let custom = customSearchEngines.first(where: { $0.id.uuidString == searchEngineId }) {
            return custom.urlTemplate
        }
        return SearchProvider.google.queryTemplate
    }
    
    public var tabManagementMode: TabManagementMode {
        didSet {
            userDefaults.set(tabManagementMode.rawValue, forKey: tabManagementModeKey)
            NotificationCenter.default.post(
                name: .tabManagementModeChanged,
                object: nil,
                userInfo: ["mode": tabManagementMode.rawValue]
            )
        }
    }

    public var startupLoadMode: StartupLoadMode {
        didSet {
            userDefaults.set(startupLoadMode.rawValue, forKey: startupLoadModeKey)
        }
    }

    public var tabUnloadTimeout: TimeInterval {
        tabManagementMode.unloadTimeout
    }

    public var enhancedFingerprintingProtection: ProtectionScope {
        didSet {
            userDefaults.set(enhancedFingerprintingProtection.rawValue, forKey: enhancedFingerprintingProtectionKey)
        }
    }

    /// Both the filter lists' `$removeparam` rules and WebKit's own link filtering.
    public var removeTrackingFromLinks: ProtectionScope {
        didSet {
            userDefaults.set(removeTrackingFromLinks.rawValue, forKey: removeTrackingFromLinksKey)
        }
    }

    public var warnBeforeHTTP: Bool {
        didSet {
            userDefaults.set(warnBeforeHTTP, forKey: warnBeforeHTTPKey)
        }
    }

    public var adBlockerEnabled: Bool {
        didSet {
            userDefaults.set(adBlockerEnabled, forKey: adBlockerEnabledKey)
            NotificationCenter.default.post(name: .adBlockerEnabledChanged, object: nil, userInfo: ["enabled": adBlockerEnabled])
        }
    }

    public var adBlockerWhitelist: [String] {
        didSet {
            if let data = try? JSONEncoder().encode(adBlockerWhitelist) {
                userDefaults.set(data, forKey: adBlockerWhitelistKey)
            }
        }
    }

    /// Hosts with Arc-style Developer Mode on: the page gets the developer bar and its tab a
    /// dashed outline. Per host: it never turns the global Developer Mode (and its capture scripts) on.
    public var developerSites: [String] = [] {
        didSet {
            if let data = try? JSONEncoder().encode(developerSites) {
                userDefaults.set(data, forKey: developerSitesKey)
            }
        }
    }

    public func isDeveloperSite(_ host: String?) -> Bool {
        guard let host, !host.isEmpty else { return false }
        return developerSites.contains(host.lowercased())
    }

    public func setDeveloperSite(_ host: String, on: Bool) {
        let host = host.lowercased()
        developerSites.removeAll { $0 == host }
        if on {
            developerSites.append(host)
        }
    }

    public var pinnedExtensionIDs: [String] = [] {
        didSet {
            if let data = try? JSONEncoder().encode(pinnedExtensionIDs) {
                userDefaults.set(data, forKey: pinnedExtensionIDsKey)
            }
        }
    }

    public var adBlockerLastUpdate: Date? {
        didSet {
            userDefaults.set(adBlockerLastUpdate, forKey: adBlockerLastUpdateKey)
        }
    }

    /// The optional lists that hide cookie notices, uBlock's first. One switch turns both.
    public static let cookieFilterLists = ["ublock-annoyances-cookies.txt", "easylist-cookie.txt"]

    public var enabledOptionalFilterLists: [String] {
        didSet {
            if let data = try? JSONEncoder().encode(enabledOptionalFilterLists) {
                userDefaults.set(data, forKey: "settings.enabledOptionalFilterLists")
            }
        }
    }
    
    /// Lets other apps drive Nook through nook:// links. Off until the person turns it on.
    public var allowNookURLs: Bool {
        didSet {
            userDefaults.set(allowNookURLs, forKey: allowNookURLsKey)
        }
    }

    public var askBeforeQuit: Bool {
        didSet {
            userDefaults.set(askBeforeQuit, forKey: askBeforeQuitKey)
        }
    }
    
    public var sidebarPosition: SidebarPosition {
        didSet {
            userDefaults.set(sidebarPosition.rawValue, forKey: sidebarPositionKey)
        }
    }
    
    public var topBarAddressView: Bool {
        didSet {
            userDefaults.set(topBarAddressView, forKey: topBarAddressViewKey)
        }
    }

    public var appearanceMode: AppearanceMode {
        didSet {
            userDefaults.set(appearanceMode.rawValue, forKey: appearanceModeKey)
            NotificationCenter.default.post(name: .appearanceModeChanged, object: nil)
        }
    }

    public var debugToggleUpdateNotification: Bool {
        didSet {
            userDefaults.set(debugToggleUpdateNotification, forKey: debugToggleUpdateNotificationKey)
        }
    }

    /// The marketing version that last ran; nil on a fresh install. Drives the what's-new card.
    public var lastSeenVersion: String? {
        didSet {
            userDefaults.set(lastSeenVersion, forKey: lastSeenVersionKey)
        }
    }


    /// Gates every developer tool: capture scripts and the DevPanel tabs.
    public var developerModeEnabled: Bool {
        didSet {
            userDefaults.set(developerModeEnabled, forKey: developerModeKey)
        }
    }

    
    public var showLinkStatusBar: Bool {
        didSet {
            userDefaults.set(showLinkStatusBar, forKey: showLinkStatusBarKey)
        }
    }

    /// Themed spaces let the desktop show through (Arc). Off by default: the blur costs
    /// WindowServer about 6% of a core while anything moves behind the window.
    public var themeTranslucency: Bool {
        didSet {
            userDefaults.set(themeTranslucency, forKey: themeTranslucencyKey)
        }
    }

    /// The card under a favorite the pointer rests on.
    public var favoritePreviews: Bool {
        didSet {
            userDefaults.set(favoritePreviews, forKey: favoritePreviewsKey)
        }
    }

    /// Hours a tab can sit unopened before it moves to the Archive; 0 is never.
    public var archiveAfter: Int {
        didSet {
            userDefaults.set(archiveAfter, forKey: archiveAfterKey)
        }
    }

    /// Send typed searches to the search engine for suggestions. Addresses and private
    /// windows are never sent, whatever this says.
    public var searchSuggestions: Bool {
        didSet {
            userDefaults.set(searchSuggestions, forKey: searchSuggestionsKey)
        }
    }

    /// Translate every page in another language into the reader's, on the device, as soon as
    /// its text appears.
    public var translateAutomatically: Bool {
        didSet {
            userDefaults.set(translateAutomatically, forKey: translateAutomaticallyKey)
        }
    }

    /// Keep visited pages' text so the command palette can find them by their words.
    public var searchPageTextInHistory: Bool {
        didSet {
            userDefaults.set(searchPageTextInHistory, forKey: searchPageTextInHistoryKey)
        }
    }

    /// Show a save panel for every download instead of writing straight into Downloads.
    public var askWhereToSaveDownloads: Bool {
        didSet {
            userDefaults.set(askWhereToSaveDownloads, forKey: Self.askWhereToSaveDownloadsKey)
        }
    }

    /// The inset, rounded corners and shadow around the web view.
    public var hideWebContentBorder: Bool {
        didSet {
            userDefaults.set(hideWebContentBorder, forKey: hideWebContentBorderKey)
        }
    }
    
    public var siteSearchEntries: [SiteSearchEntry] {
        didSet {
            if let data = try? JSONEncoder().encode(siteSearchEntries) {
                userDefaults.set(data, forKey: siteSearchEntriesKey)
            }
        }
    }
    
    public var tabLayout: TabLayout {
        didSet {
            userDefaults.set(tabLayout.rawValue, forKey: tabLayoutKey)
            // When tabs are on top, URL bar can't be in the sidebar
        }
    }

    public var didFinishOnboarding: Bool {
        didSet {
            userDefaults.set(didFinishOnboarding, forKey: didFinishOnboardingKey)
        }
    }

    public var didImportFromArc: Bool {
        didSet {
            userDefaults.set(didImportFromArc, forKey: didImportFromArcKey)
        }
    }

    public static let linkPreviewsDidChange = Notification.Name("NookLinkPreviewsDidChange")

    /// Shift-Return in the command palette looks the typed text up and writes a page from what it read.
    public var lookupEnabled: Bool {
        didSet { userDefaults.set(lookupEnabled, forKey: lookupEnabledKey) }
    }

    /// Shift-hover over a link shows an on-device summary of the page it opens.
    public var linkPreviews: Bool {
        didSet {
            userDefaults.set(linkPreviews, forKey: linkPreviewsKey)
            if linkPreviews != oldValue {
                NotificationCenter.default.post(name: Self.linkPreviewsDidChange, object: nil, userInfo: ["enabled": linkPreviews])
            }
        }
    }

    public var syncEnabled: Bool {
        didSet {
            userDefaults.set(syncEnabled, forKey: syncEnabledKey)
        }
    }

    public var syncOfferShown: Bool {
        didSet {
            userDefaults.set(syncOfferShown, forKey: syncOfferShownKey)
        }
    }

    /// Stable identity for this Mac's Device record, created on first read and
    /// never synced.
    public var syncDeviceID: UUID {
        if let raw = userDefaults.string(forKey: syncDeviceIDKey), let id = UUID(uuidString: raw) {
            return id
        }
        let id = UUID()
        userDefaults.set(id.uuidString, forKey: syncDeviceIDKey)
        return id
    }



    /// Move a playing video into a panel above the sidebar media bar when its tab is left.
    public var autoPictureInPicture: Bool {
        didSet {
            userDefaults.set(autoPictureInPicture, forKey: autoPictureInPictureKey)
        }
    }

    /// A tab opened from a link sits under the page that opened it.
    public var nestTabsFromLinks: Bool {
        didSet {
            userDefaults.set(nestTabsFromLinks, forKey: nestTabsFromLinksKey)
        }
    }

    public init() {
        // A new install starts with the blocker on; anyone who has run Nook keeps their choice.
        // Checked before register(defaults:), which would make both keys read as present.
        if userDefaults.object(forKey: didFinishOnboardingKey) == nil,
           userDefaults.object(forKey: adBlockerEnabledKey) == nil {
            userDefaults.set(true, forKey: adBlockerEnabledKey)
        }

        // Register default values
        userDefaults.register(defaults: [
            searchEngineKey: SearchProvider.google.rawValue,
            tabManagementModeKey: TabManagementMode.standard.rawValue,
            adBlockerEnabledKey: false,
            debugToggleUpdateNotificationKey: false,
            askBeforeQuitKey: true,
            allowNookURLsKey: false,
            externalLinksInMiniWindowKey: true,
            sidebarPositionKey: SidebarPosition.left.rawValue,
            topBarAddressViewKey: false,

            showLinkStatusBarKey: true,
            favoritePreviewsKey: true,
            archiveAfterKey: 0,
            themeTranslucencyKey: true,
            searchPageTextInHistoryKey: false,
            searchSuggestionsKey: true,
            translateAutomaticallyKey: true,
            warnBeforeHTTPKey: true,
            Self.askWhereToSaveDownloadsKey: false,
            hideWebContentBorderKey: false,
            didFinishOnboardingKey: false,
            tabLayoutKey: TabLayout.sidebar.rawValue,
            appearanceModeKey: AppearanceMode.system.rawValue,
            didImportFromArcKey: false,
            linkPreviewsKey: false,
            lookupEnabledKey: true,
            syncEnabledKey: false,
            syncOfferShownKey: false,
            autoPictureInPictureKey: false,
            nestTabsFromLinksKey: true,
        ])

        // Initialize properties from UserDefaults
        // This will use the registered defaults if no value is set

        // searchEngineId: backward compatible — existing "google" string still works
        self.searchEngineId = userDefaults.string(forKey: searchEngineKey) ?? SearchProvider.google.rawValue

        if let ceData = userDefaults.data(forKey: customSearchEnginesKey),
           let decoded = try? JSONDecoder().decode([CustomSearchEngine].self, from: ceData) {
            self.customSearchEngines = decoded
        } else {
            self.customSearchEngines = []
        }

        if let spData = userDefaults.data(forKey: sitePermissionsKey),
           let decodedPermissions = try? JSONDecoder().decode([String: SitePermissionRecord].self, from: spData) {
            self.sitePermissions = decodedPermissions
        } else {
            self.sitePermissions = [:]
        }

        if let data = userDefaults.data(forKey: extensionSetsKey),
           let decoded = try? JSONDecoder().decode(ExtensionSets.self, from: data) {
            self.extensionSets = decoded
        }

        // Initialize tab management mode (with migration from old timeout)
        let resolvedMode: TabManagementMode
        if userDefaults.object(forKey: tabManagementModeKey) == nil,
           let oldTimeout = userDefaults.object(forKey: tabUnloadTimeoutKey) as? Double {
            if oldTimeout <= 600 {
                resolvedMode = .powerSaving
            } else if oldTimeout <= 3600 {
                resolvedMode = .standard
            } else {
                resolvedMode = .performance
            }
            userDefaults.set(resolvedMode.rawValue, forKey: tabManagementModeKey)
        } else {
            resolvedMode = TabManagementMode(
                rawValue: userDefaults.string(forKey: tabManagementModeKey) ?? TabManagementMode.standard.rawValue
            ) ?? .standard
        }
        self.tabManagementMode = resolvedMode
        self.startupLoadMode = StartupLoadMode(
            rawValue: userDefaults.string(forKey: startupLoadModeKey) ?? ""
        ) ?? .favoritesAndSpace
        let legacyBlockCrossSiteTrackingKey = "settings.blockCrossSiteTracking"
        if userDefaults.bool(forKey: legacyBlockCrossSiteTrackingKey) {
            userDefaults.set(true, forKey: adBlockerEnabledKey)
        }
        userDefaults.removeObject(forKey: legacyBlockCrossSiteTrackingKey)
        self.adBlockerEnabled = userDefaults.bool(forKey: adBlockerEnabledKey)
        // Both protections cover every window unless the person chose otherwise, as on the
        // phone (2026-12-09; they were private windows only on the Mac).
        self.enhancedFingerprintingProtection = ProtectionScope(
            rawValue: userDefaults.string(forKey: enhancedFingerprintingProtectionKey) ?? ""
        ) ?? .allWindows
        self.removeTrackingFromLinks = ProtectionScope(
            rawValue: userDefaults.string(forKey: removeTrackingFromLinksKey) ?? ""
        ) ?? .allWindows
        self.warnBeforeHTTP = userDefaults.bool(forKey: warnBeforeHTTPKey)
        if let wlData = userDefaults.data(forKey: adBlockerWhitelistKey),
           let decoded = try? JSONDecoder().decode([String].self, from: wlData) {
            self.adBlockerWhitelist = decoded
        } else {
            self.adBlockerWhitelist = []
        }
        if let sitesData = userDefaults.data(forKey: developerSitesKey),
           let sites = try? JSONDecoder().decode([String].self, from: sitesData) {
            self.developerSites = sites
        }
        if let pinnedData = userDefaults.data(forKey: pinnedExtensionIDsKey),
           let pinnedIDs = try? JSONDecoder().decode([String].self, from: pinnedData) {
            self.pinnedExtensionIDs = pinnedIDs
        } else {
            self.pinnedExtensionIDs = []
        }
        self.adBlockerLastUpdate = userDefaults.object(forKey: adBlockerLastUpdateKey) as? Date
        var optionalLists = Self.cookieFilterLists
        if let optData = userDefaults.data(forKey: "settings.enabledOptionalFilterLists"),
           let optDecoded = try? JSONDecoder().decode([String].self, from: optData) {
            optionalLists = optDecoded
        }
        // Cookie notices are hidden by two lists together, uBlock's and EasyList Cookie, as Brave
        // does (2026-12-09; uBlock's alone until then). Whoever has uBlock's on gets both, once;
        // whoever turned it off keeps neither.
        let cookieListsKey = "settings.cookieListsPaired"
        if !userDefaults.bool(forKey: cookieListsKey) {
            if optionalLists.contains(Self.cookieFilterLists[0]), !optionalLists.contains(Self.cookieFilterLists[1]) {
                optionalLists.append(Self.cookieFilterLists[1])
                if userDefaults.data(forKey: "settings.enabledOptionalFilterLists") != nil,
                   let data = try? JSONEncoder().encode(optionalLists) {
                    userDefaults.set(data, forKey: "settings.enabledOptionalFilterLists")
                }
            }
            userDefaults.set(true, forKey: cookieListsKey)
        }
        self.enabledOptionalFilterLists = optionalLists
        self.debugToggleUpdateNotification = userDefaults.bool(forKey: debugToggleUpdateNotificationKey)
        self.lastSeenVersion = userDefaults.string(forKey: lastSeenVersionKey)
        self.externalLinksInMiniWindow = userDefaults.bool(forKey: externalLinksInMiniWindowKey)
        self.askBeforeQuit = userDefaults.bool(forKey: askBeforeQuitKey)
        self.allowNookURLs = userDefaults.bool(forKey: allowNookURLsKey)
        self.sidebarPosition = SidebarPosition(rawValue: userDefaults.string(forKey: sidebarPositionKey) ?? "left") ?? SidebarPosition.left
        // The top-bar layout is retired; a stored yes from Nook must not bring it back.
        self.topBarAddressView = false
        self.developerModeEnabled = userDefaults.bool(forKey: developerModeKey)
        self.showLinkStatusBar = userDefaults.bool(forKey: showLinkStatusBarKey)
        self.favoritePreviews = userDefaults.bool(forKey: favoritePreviewsKey)
        self.archiveAfter = userDefaults.integer(forKey: archiveAfterKey)
        self.themeTranslucency = userDefaults.bool(forKey: themeTranslucencyKey)
        self.searchPageTextInHistory = userDefaults.bool(forKey: searchPageTextInHistoryKey)
        self.searchSuggestions = userDefaults.bool(forKey: searchSuggestionsKey)
        self.translateAutomatically = userDefaults.bool(forKey: translateAutomaticallyKey)
        self.askWhereToSaveDownloads = userDefaults.bool(forKey: Self.askWhereToSaveDownloadsKey)
        self.hideWebContentBorder = userDefaults.bool(forKey: hideWebContentBorderKey)
        self.tabLayout = TabLayout(rawValue: userDefaults.string(forKey: tabLayoutKey) ?? TabLayout.sidebar.rawValue) ?? .sidebar
        self.appearanceMode = AppearanceMode(rawValue: userDefaults.string(forKey: appearanceModeKey) ?? AppearanceMode.system.rawValue) ?? .system
        self.didFinishOnboarding = userDefaults.bool(forKey: didFinishOnboardingKey)
        self.didImportFromArc = userDefaults.bool(forKey: didImportFromArcKey)
        self.linkPreviews = userDefaults.bool(forKey: linkPreviewsKey)
        self.lookupEnabled = userDefaults.bool(forKey: lookupEnabledKey)
        self.syncEnabled = userDefaults.bool(forKey: syncEnabledKey)
        self.syncOfferShown = userDefaults.bool(forKey: syncOfferShownKey)
        self.autoPictureInPicture = userDefaults.bool(forKey: autoPictureInPictureKey)
        self.nestTabsFromLinks = userDefaults.bool(forKey: nestTabsFromLinksKey)

        // Settings cut on 2026-12-13 (owner: "scraping away all of the extra stuff"): whatever
        // was chosen before, each is back at its default and no longer offered.
        self.allowNookURLs = false
        self.sidebarPosition = .left
        self.developerModeEnabled = false
        self.hideWebContentBorder = false
        self.searchPageTextInHistory = false
        // Off (owner, 2026-12-15: "I want each new tab to be its own tab, not like a thing
        // within a folder"): a tab opened from a page goes right after it instead.
        self.nestTabsFromLinks = false
        self.startupLoadMode = .nothing
        self.tabManagementMode = .standard

        if let data = userDefaults.data(forKey: siteSearchEntriesKey),
           let decoded = try? JSONDecoder().decode([SiteSearchEntry].self, from: data) {
            self.siteSearchEntries = decoded
        } else {
            self.siteSearchEntries = SiteSearchEntry.defaultSites
        }

        // Remove any leftover plaintext API keys from before Keychain migration
    }

    /// Call once after ExtensionManager is ready on first launch to pin all existing extensions.
    public func migrateExtensionPinStateIfNeeded(installedExtensionIDs: [String]) {
        let migrationKey = "settings.pinnedExtensionIDsMigrated"
        guard !userDefaults.bool(forKey: migrationKey) else { return }
        userDefaults.set(true, forKey: migrationKey)

        // Pin all currently installed extensions so existing users
        // see the same URL bar they had before the library button was added
        if pinnedExtensionIDs.isEmpty {
            pinnedExtensionIDs = installedExtensionIDs
        }
    }

}

// MARK: - Notification Names
extension Notification.Name {
    public static let tabManagementModeChanged = Notification.Name("tabManagementModeChanged")
    public static let appearanceModeChanged = Notification.Name("appearanceModeChanged")
    public static let adBlockerEnabledChanged = Notification.Name("adBlockerEnabledChanged")
    public static let adBlockerStateChanged = Notification.Name("adBlockerStateChanged")
}

// MARK: - Tab Layout

public enum AppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

public enum TabLayout: String, CaseIterable, Identifiable {
    case sidebar
    case topOfWindow

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .sidebar: return "Sidebar"
        case .topOfWindow: return "Top of Window"
        }
    }
}

// MARK: - Tab Management Mode

public enum TabManagementMode: String, CaseIterable, Identifiable {
    case powerSaving
    case standard
    case performance

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .powerSaving: return "Power Saving"
        case .standard: return "Standard"
        case .performance: return "Performance"
        }
    }

    public var description: String {
        switch self {
        case .powerSaving: return "Aggressively unloads tabs to minimize memory and battery usage. Best for laptops on battery."
        case .standard: return "Balanced tab management for everyday browsing."
        case .performance: return "Keeps tabs loaded longer for power users with many tabs open."
        }
    }

    public var icon: String {
        switch self {
        case .powerSaving: return "leaf.fill"
        case .standard: return "speedometer"
        case .performance: return "bolt.fill"
        }
    }

    public var unloadTimeout: TimeInterval {
        switch self {
        case .powerSaving: return 300       // 5 minutes
        case .standard: return 1800         // 30 minutes
        case .performance: return 14400     // 4 hours
        }
    }

    public var maxLoadedTabs: Int? {
        switch self {
        case .powerSaving: return 8
        case .standard: return nil
        case .performance: return nil
        }
    }

    public var unloadsOnBackground: Bool {
        switch self {
        case .powerSaving: return true
        case .standard: return false
        case .performance: return false
        }
    }

    /// Number of tabs to keep loaded (in addition to current) under memory pressure.
    /// nil means use fraction-based approach instead.
    public var memoryPressureKeepCount: Int? {
        switch self {
        case .powerSaving: return 2
        case .standard: return nil
        case .performance: return nil
        }
    }

    /// Fraction of loaded tabs to unload under memory pressure (used when keepCount is nil).
    public var memoryPressureUnloadFraction: Double {
        switch self {
        case .powerSaving: return 1.0  // Not used — keepCount takes precedence for powerSaving
        case .standard: return 0.5
        case .performance: return 0.25
        }
    }
}

// MARK: - Startup Load Mode

public enum StartupLoadMode: String, CaseIterable, Identifiable {
    case nothing
    case favorites
    case favoritesAndSpace

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .nothing: return "Last Tab Only"
        case .favorites: return "Last Tab & Favorites"
        case .favoritesAndSpace: return "Last Tab, Favorites & Open Tabs"
        }
    }

    public var description: String {
        switch self {
        case .nothing: return "Only your last open tab is loaded. Other tabs load when selected."
        case .favorites: return "Your last open tab and favorites are loaded on start. Other tabs load when selected."
        case .favoritesAndSpace: return "Your last open tab, favorites, and open tabs are loaded on start."
        }
    }
}
