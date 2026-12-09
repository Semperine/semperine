// Licensed under GPL-3.0. See LICENSE.
//
//  FaviconWarmer.swift
//  NookWeb
//
//  Fills the favicon cache for saved tabs that have not been opened, so a row shows its site's
//  icon rather than a globe. One fetch per host, a few at a time, and a host that has no icon
//  is not asked again this launch.
//

import Foundation

public actor FaviconWarmer {
    public static let shared = FaviconWarmer()

    private static let maxConcurrent = 4

    private var inFlight: [String: Task<Bool, Never>] = [:]
    private var missing: Set<String> = []
    private var running = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    /// True once an icon for `url`'s host is in the cache, fetching it if it was not.
    public func warm(_ url: URL) async -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let key = FaviconCache.key(for: url), !missing.contains(key) else { return false }
        if await FaviconCache.shared.cachedImage(for: key) != nil { return true }
        if let task = inFlight[key] { return await task.value }
        let task = Task { await self.fetch(url, key: key) }
        inFlight[key] = task
        let found = await task.value
        inFlight[key] = nil
        if !found { missing.insert(key) }
        return found
    }

    private func fetch(_ url: URL, key: String) async -> Bool {
        await acquire()
        defer { release() }
        // Only the site's root icon, asked for without cookies. A saved tab's own address is never
        // requested until the tab is opened: it can carry a token, and a launch must not visit
        // every saved page. The icon the page names replaces this one when the tab loads.
        if let root = URL(string: "/favicon.ico", relativeTo: url)?.absoluteURL,
           let image = await PageSession.downloadImage(from: root) {
            FaviconCache.shared.store(image, for: key)
            return true
        }
        return false
    }

    private func acquire() async {
        if running < Self.maxConcurrent { running += 1; return }
        await withCheckedContinuation { waiters.append($0) }
    }

    private func release() {
        if waiters.isEmpty { running -= 1 } else { waiters.removeFirst().resume() }
    }
}
