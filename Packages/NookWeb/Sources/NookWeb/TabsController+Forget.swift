// Licensed under GPL-3.0. See LICENSE.
//
//  TabsController+Forget.swift
//  NookWeb
//
//  Forgetting websites, after DuckDuckGo's Fire Button and Brave's Shred: one site's cookies,
//  storage and history (Forget This Site), or every site's data but the ones the person keeps
//  (Clear Website Data). The sites kept are those in favorites and pinned tabs: they are the
//  sites the person chose to keep, so they stay signed in without asking about each one.
//

import Foundation
import WebKit
import NookTabsCore

extension TabsController {
    /// Every site that favorites and pinned tabs point at, in every space, as lowercased hosts.
    public var keptHosts: Set<String> {
        var hosts = Set<String>()
        func collect(_ parent: Parent) {
            for item in children(of: parent) {
                if item.isFolder {
                    collect(.folder(itemID: item.id))
                } else {
                    for url in [item.url, currentURL(for: item)] {
                        if let host = url?.host?.lowercased() { hosts.insert(host) }
                    }
                }
            }
        }
        for space in orderedSpaces {
            collect(.favorites(spaceID: space.id))
            collect(.pinned(spaceID: space.id))
            collect(.bookmarks(spaceID: space.id))
        }
        return hosts
    }

    /// The stores regular tabs keep data in: each space's, and the default one that earlier
    /// builds and link previews used. Never a private window's, which forgets on its own.
    private var persistentDataStores: [WKWebsiteDataStore] {
        allSpaceProfiles.map(\.dataStore).filter(\.isPersistent) + [WKWebsiteDataStore.default()]
    }

    /// Removes every site's cookies, storage and caches except the sites in `keeping`.
    /// Returns how many sites were cleared.
    @discardableResult
    public func clearWebsiteData(keeping kept: Set<String>) async -> Int {
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        var cleared = Set<String>()
        for store in persistentDataStores {
            let records = await store.dataRecords(ofTypes: types)
            let doomed = records.filter { record in !kept.contains { Self.host($0, isIn: record.displayName) } }
            guard !doomed.isEmpty else { continue }
            await store.removeData(ofTypes: types, for: doomed)
            cleared.formUnion(doomed.map(\.displayName))
        }
        return cleared.count
    }

    /// Empties every space's caches (disk, memory, fetch and offline caches) and keeps
    /// cookies and storage, so no site signs out (owner, 2026-12-15: the plain Clear Cache).
    public func clearCaches() async {
        let types: Set<String> = [
            WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache,
            WKWebsiteDataTypeFetchCache, WKWebsiteDataTypeOfflineWebApplicationCache,
        ]
        for store in persistentDataStores {
            await store.removeData(ofTypes: types, modifiedSince: .distantPast)
        }
    }

    /// Forgets one site: its cookies, storage and caches in every space's store (by the
    /// registrable domain WebKit groups records under, so the sign-in on accounts.example.com
    /// goes with www.example.com), and its history rows. Closing its tabs is the caller's choice.
    public func forgetSite(_ host: String) async {
        let host = host.lowercased()
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        var domains = Set<String>()
        for store in persistentDataStores {
            let records = await store.dataRecords(ofTypes: types)
            let matching = records.filter { Self.host(host, isIn: $0.displayName) }
            guard !matching.isEmpty else { continue }
            domains.formUnion(matching.map { $0.displayName.lowercased() })
            await store.removeData(ofTypes: types, for: matching)
        }
        // History by the same reach as the data: the registrable domain when WebKit had any
        // record of the site, else the host itself.
        history?.forgetSite(domains.isEmpty ? [host] : domains)
    }

    /// Whether `host` is `domain` or a subdomain of it.
    nonisolated static func host(_ host: String, isIn domain: String) -> Bool {
        let host = host.lowercased(), domain = domain.lowercased()
        return !domain.isEmpty && (host == domain || host.hasSuffix("." + domain))
    }
}
