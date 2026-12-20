// Licensed under GPL-3.0. See LICENSE.
//
//  BrowserManager+Import.swift
//  Nook
//

import Foundation
import OSLog
import NookTabsCore
import NookWeb
import SwiftUI

extension BrowserManager {
    /// Arc's sidebar in Semperine's shape (owner, 2026-12-18: Arc closes on 2026-12-22): one
    /// space, so nothing lands out of sight. Arc's favorites and, with one Arc space, its pinned
    /// tabs and folders go to the top of the bookmarks in Arc's order (bookmarks replace pinned
    /// tabs); with several spaces, each becomes a bookmarks folder in the space's colour holding
    /// its pinned tabs and folders. Today tabs come in as tabs. Extensions and the last 30
    /// days of archived tabs come over as before. Returns what came in as a sentence, or nil when
    /// nothing did.
    @discardableResult
    func importArcData() async -> String? {
        let result = await importManager.importArcSidebarData()
        if let card = importManager.arcMembershipCard() {
            try? card.write(to: TabsController.defaultDirectory.deletingLastPathComponent()
                .appendingPathComponent("ArcMembershipCard.json"), options: .atomic)
        }
        pendingExtensionImports += importManager.arcExtensionIDs()
        installPendingExtensionImports()
        guard let window = importWindow, let spaceID = importSpaceID(window), !result.spaces.isEmpty else { return nil }

        var tabCount = 0, folderCount = 0
        // Arc shows a profile's favorites in each of its spaces: bring each profile's once.
        var profiles: [String] = []
        for space in result.spaces where !profiles.contains(space.profile) { profiles.append(space.profile) }
        var seen = Set<String>()
        let favorites = profiles.flatMap { result.favorites[$0] ?? [] }.filter { node in
            guard case let .tab(url, _, _) = node else { return true }
            return seen.insert(url).inserted
        }
        importArc(favorites, into: .pinned(spaceID: spaceID), window: window, tabs: &tabCount, folders: &folderCount)

        if result.spaces.count == 1 {
            importArc(result.spaces[0].pinned, into: .pinned(spaceID: spaceID), window: window, tabs: &tabCount, folders: &folderCount)
        } else {
            for space in result.spaces where !space.pinned.isEmpty {
                guard let folderID = tabs.addBookmarkFolder(space.title, tint: space.accentHex.flatMap(arcTint), in: window)
                else { continue }
                folderCount += 1
                importArc(space.pinned, into: .folder(itemID: folderID), window: window, tabs: &tabCount, folders: &folderCount)
            }
        }
        for space in result.spaces {
            importArc(space.unpinned, into: .tabs(spaceID: spaceID), window: window, tabs: &tabCount, folders: &folderCount)
        }
        // Bookmarks replace pinned tabs: Arc's favorites and pinned tabs go to the top of the
        // bookmarks now, in Arc's order, rather than showing above the line until the next launch.
        tabs.foldPinnedIntoBookmarks()
        // Tabs keep no folders: the ones that came in with Today tabs go to the bookmarks.
        tabs.foldFoldersIntoBookmarks()
        tabs.setAllFolders(open: false, space: spaceID)
        for folder in tabs.bookmarkFolders(in: window) { tabs.setFolder(folder.item.id, open: false) }

        let spaceIDs = Dictionary(result.spaces.map { ($0.id, spaceID) }, uniquingKeysWith: { first, _ in first })
        let archived = tabs.importArchive(arcArchiveEntries(result.archive, spaceIDs: spaceIDs, existing: tabs.archive.entries))
        nookSettings?.didImportFromArc = true
        Self.importLog.notice("Arc import: \(archived) archived tabs")
        return arcImportSummary(spaces: 0, tabs: tabCount, folders: folderCount, rules: 0, archived: archived)
    }

    /// The folder colour nearest an Arc space's colour, or none for a grey one.
    private func arcTint(_ hex: String) -> String? {
        let digits = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard digits.count >= 6, let value = UInt32(digits.prefix(6), radix: 16) else { return nil }
        let r = Double((value >> 16) & 0xFF) / 255, g = Double((value >> 8) & 0xFF) / 255, b = Double(value & 0xFF) / 255
        let high = max(r, g, b), low = min(r, g, b), range = high - low
        guard high > 0, range / high > 0.18 else { return "gray" }
        var hue: Double
        if high == r { hue = 60 * ((g - b) / range).truncatingRemainder(dividingBy: 6) }
        else if high == g { hue = 60 * ((b - r) / range + 2) }
        else { hue = 60 * ((r - g) / range + 4) }
        if hue < 0 { hue += 360 }
        let hues: [(String, Double)] = [("red", 0), ("orange", 30), ("yellow", 52), ("green", 125),
                                        ("mint", 175), ("blue", 212), ("purple", 280), ("pink", 330), ("red", 360)]
        return hues.min { abs($0.1 - hue) < abs($1.1 - hue) }?.0
    }

    func importDiaData() async {
        let result = await importManager.importDiaData()
        guard let window = importWindow, let spaceID = importSpaceID(window) else { return }

        importTabs(result.favoriteTabs.map(\.url), into: .favorites(spaceID: spaceID), window: window)
        importTabs(result.windowTabs.map(\.url), into: .tabs(spaceID: spaceID), window: window)
    }

    func importSafariData(from directoryURL: URL, importBookmarks: Bool, importHistory: Bool) async {
        let result = await importManager.importSafariData(
            from: directoryURL,
            importBookmarks: importBookmarks,
            importHistory: importHistory
        )

        if !result.bookmarks.isEmpty, let window = importWindow, let spaceID = importSpaceID(window) {
            let favoritesBookmarks = result.bookmarks.filter { $0.folder == "Favorites" }
            let otherBookmarks = result.bookmarks.filter { $0.folder != "Favorites" }

            importTabs(favoritesBookmarks.map(\.url), into: .favorites(spaceID: spaceID), window: window)

            var folderGroups: [String: [SafariBookmark]] = [:]
            var unfolderedBookmarks: [SafariBookmark] = []
            for bookmark in otherBookmarks {
                if let folder = bookmark.folder, !folder.isEmpty {
                    folderGroups[folder, default: []].append(bookmark)
                } else {
                    unfolderedBookmarks.append(bookmark)
                }
            }

            importTabs(unfolderedBookmarks.map(\.url), into: .tabs(spaceID: spaceID), window: window)
            for (folderName, bookmarks) in folderGroups.sorted(by: { $0.key > $1.key }) {
                guard let folderID = tabs.createFolder(title: folderName, in: .pinned(spaceID: spaceID), after: nil) else { continue }
                importTabs(bookmarks.map(\.url), into: .folder(itemID: folderID), window: window)
            }
        }

        if !result.history.isEmpty {
            let profileId = historyManager.currentProfileId
            historyManager.importVisits(result.history.compactMap { entry in
                guard let url = URL(string: entry.url) else { return nil }
                return HistoryVisit(url: url, title: entry.title, timestamp: entry.visitDate,
                                    tabId: nil, profileId: profileId)
            })
        }
    }

    /// Installs imported extensions from the Chrome Web Store one at a time, each through its
    /// permission sheet. Onboarding has no browser window to show one, so it waits for the first.
    func installPendingExtensionImports() {
        guard !pendingExtensionImports.isEmpty, !tabs.regularWindows.isEmpty, let manager = extensionManager else { return }
        let ids = pendingExtensionImports
        pendingExtensionImports = []
        Task { @MainActor in
            for id in ids where !manager.installedExtensions.contains(where: { $0.id == id }) {
                let result = await withCheckedContinuation { continuation in
                    manager.installFromWebStore(extensionId: id) { continuation.resume(returning: $0) }
                }
                if case .failure(let error) = result {
                    Self.importLog.error("Extension \(id, privacy: .public) not imported: \(String(describing: error), privacy: .public)")
                }
            }
        }
    }

    private static let importLog = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Nook", category: "Import")

    // MARK: - Helpers

    /// A regular window: intents need one to pick the main tree. Imports never go to a private
    /// window. Onboarding imports run before any browser window registers; an unregistered window
    /// state still targets the main tree, and background opens never select in it.
    private var importWindow: BrowserWindowState? {
        windowRegistry?.mostRecentRegularWindow ?? BrowserWindowState()
    }

    private func importSpaceID(_ window: BrowserWindowState) -> UUID? {
        window.spaceID ?? tabs.orderedSpaces.first?.id
    }

    /// Adds Arc's tree under `parent` in source order. A folder Nook cannot hold there (in
    /// favorites, or past the depth limit) gives its tabs to the parent instead.
    private func importArc(_ nodes: [ArcNode], into parent: Parent, window: BrowserWindowState,
                           tabs tabCount: inout Int, folders folderCount: inout Int) {
        for node in nodes.reversed() {
            switch node {
            case let .tab(string, title, customTitle):
                guard let url = URL(string: string), ["http", "https", "file"].contains(url.scheme?.lowercased()),
                      let id = tabs.open(url: url, in: window, placement: .background, parent: parent, title: title)
                else { continue }
                tabCount += 1
                if let customTitle { tabs.rename(id, customTitle) }
            case let .folder(title, children):
                if let folderID = tabs.createFolder(title: title, in: parent, after: nil) {
                    folderCount += 1
                    importArc(children, into: .folder(itemID: folderID), window: window, tabs: &tabCount, folders: &folderCount)
                } else {
                    importArc(children, into: parent, window: window, tabs: &tabCount, folders: &folderCount)
                }
            }
        }
    }

    /// Adds tabs under `parent` in source order without loading pages or changing selection.
    /// `open` inserts at the top, so the list goes in reversed.
    private func importTabs(_ urls: [String], into parent: Parent, window: BrowserWindowState) {
        for string in urls.reversed() {
            guard let url = URL(string: string), url.scheme != nil else { continue }
            tabs.open(url: url, in: window, placement: .background, parent: parent)
        }
    }
}
