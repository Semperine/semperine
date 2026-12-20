// Licensed under GPL-3.0. See LICENSE.
//
//  TabsController+Bookmarks.swift
//
//  Bookmarks: links and folders in a space's own section (`Parent.bookmarks`), synced like
//  favorites and pinned tabs but never shown as tabs. They open from the Bookmarks button, in a
//  new tab (owner, 2026-12-13: "a proper bookmarks folder that can sync between the devices…
//  hidden behind a button… Obv doesnt replace folders"). Private windows have none.
//

import Foundation
import NookTabsCore

extension TabsController {
    /// The bookmarks section of the window's space, or nil in a private window.
    public func bookmarksParent(in window: BrowserWindowState) -> Parent? {
        guard !window.isIncognito, let spaceID = window.spaceID else { return nil }
        return .bookmarks(spaceID: spaceID)
    }

    /// The bookmark, anywhere in the window's bookmarks, that points at `url`.
    public func bookmark(for url: URL, in window: BrowserWindowState) -> Item? {
        guard let root = bookmarksParent(in: window) else { return nil }
        let key = Self.bookmarkKey(url)
        func find(_ parent: Parent) -> Item? {
            for item in children(of: parent) {
                if item.isFolder {
                    if let hit = find(.folder(itemID: item.id)) { return hit }
                } else if let itemURL = item.url, Self.bookmarkKey(itemURL) == key {
                    return item
                }
            }
            return nil
        }
        return find(root)
    }

    /// Adds `url` at the end of the window's bookmarks, or of `folder` when given.
    @discardableResult
    public func addBookmark(url: URL, title: String, in window: BrowserWindowState, folder: UUID? = nil) -> UUID? {
        guard let root = bookmarksParent(in: window), case .bookmarks(let spaceID) = root,
              let owner = owner(ofSpace: spaceID) else { return nil }
        let parent = folder.map { Parent.folder(itemID: $0) } ?? root
        let id = UUID()
        let after = children(of: parent).last?.id
        guard perform(owner, "addBookmark", { try $0.createTab(id: id, url: url, title: title, in: parent, after: after) }) != nil else {
            return nil
        }
        return id
    }

    /// Bookmarks the page, or takes it out of the bookmarks when it is already there.
    public func toggleBookmark(url: URL, title: String, in window: BrowserWindowState) {
        if let existing = bookmark(for: url, in: window) {
            remove(existing.id)
        } else {
            addBookmark(url: url, title: title, in: window)
        }
    }

    /// Moves a pinned tab, a favorite or a folder (with everything in it) into the bookmarks.
    /// Their pages end: a bookmark is a link, not a tab.
    public func moveToBookmarks(_ itemID: UUID, in window: BrowserWindowState) {
        moveToBookmarks([itemID], in: window)
    }

    /// Moves tabs and folders dragged onto the bookmarks into them, in order: into `parent`
    /// (the bookmarks' top level when nil), just above `anchor`, or at the end when it is nil.
    /// Their pages end. Items already in the bookmarks are left alone.
    public func moveToBookmarks(_ itemIDs: [UUID], in window: BrowserWindowState, parent: Parent? = nil, before anchor: UUID? = nil) {
        guard let root = bookmarksParent(in: window) else { return }
        let parent = parent ?? root
        let candidates = itemIDs.filter { tree.item($0) != nil && !isBookmark($0) }
        // A tab inside a moved folder travels with it.
        let ids = candidates.filter { id in
            !candidates.contains { $0 != id && tree.subtree(of: $0).contains(id) }
        }
        guard !ids.isEmpty else { return }
        let moving = Set(ids.flatMap { tree.subtree(of: $0) })
        if case .folder(let folderID) = parent, moving.contains(folderID) { return }
        // The Mac keeps its bookmarks behind the sidebar's bookmark button (owner, 2026-12-19:
        // "the bookmarks on desktop are still not in the small icon"): a tab dragged in or added
        // stays among the tabs, marked, and the bookmark is a copy of its link; anything else
        // moved there (a pinned tab, a folder) ends its pages, since no row shows them. The
        // phone's bookmarks are live rows in its list, so a tab moves there page and all.
        #if os(macOS)
        let copies = Set(ids.filter { id in
            guard let item = tree.item(id), !item.isFolder, case .tabs = tree.section(of: id) else { return false }
            return true
        })
        let ending = moving.subtracting(copies)
        moveSelectionOff(ending)
        for id in ending { endSession(id) }
        #else
        let copies: Set<UUID> = []
        #endif
        let siblings = children(of: parent).map(\.id).filter { !moving.contains($0) }
        var after: UUID?
        if let anchor, let index = siblings.firstIndex(of: anchor) {
            after = index > 0 ? siblings[index - 1] : nil
        } else {
            after = siblings.last
        }
        grouped {
            for id in ids {
                if copies.contains(id), let item = tree.item(id), let url = currentURL(for: item) {
                    guard bookmark(for: url, in: window) == nil, let owner = owner(ofItem: id) else { continue }
                    let copy = UUID()
                    let name = title(for: item)
                    let anchor = after
                    if perform(owner, "addBookmark", { try $0.createTab(id: copy, url: url, title: name, in: parent, after: anchor) }) != nil {
                        after = copy
                    }
                } else {
                    move(id, to: parent, after: after)
                    after = id
                }
            }
        }
    }

    /// Lifts everything in a bookmark folder out to where the folder was, in order, and removes
    /// the folder: for a folder moved in whole when only its contents were wanted.
    public func ungroupBookmarkFolder(_ folderID: UUID) {
        guard let folder = item(folderID), folder.isFolder, isBookmark(folderID) else { return }
        var after = folderID
        for child in children(of: .folder(itemID: folderID)) {
            move(child.id, to: folder.parent, after: after)
            after = child.id
        }
        guard children(of: .folder(itemID: folderID)).isEmpty else { return }
        remove(folderID)
    }

    /// A new, empty folder at the end of the window's bookmarks, for naming at once.
    @discardableResult
    public func newBookmarkFolder(in window: BrowserWindowState, parent: Parent? = nil) -> UUID? {
        guard let root = bookmarksParent(in: window) else { return nil }
        let parent = parent ?? root
        return createFolder(title: "New Folder", in: parent, after: children(of: parent).last?.id)
    }

    /// A named folder at the end of the window's bookmarks (or of `parent`), as an import makes.
    @discardableResult
    public func addBookmarkFolder(_ title: String, tint: String? = nil, in window: BrowserWindowState, parent: Parent? = nil) -> UUID? {
        guard let root = bookmarksParent(in: window) else { return nil }
        let parent = parent ?? root
        guard let id = createFolder(title: title, in: parent, after: children(of: parent).last?.id) else { return nil }
        if let tint { setTint(id, tint) }
        return id
    }

    /// One row of the bookmarks as a list shows them: a link or folder, and whether the folder is
    /// open with its contents in the rows under it.
    public struct BookmarkLine: Equatable, Sendable {
        public let id: UUID
        public let isOpenFolder: Bool
        public init(id: UUID, isOpenFolder: Bool) {
            self.id = id
            self.isOpenFolder = isOpenFolder
        }
    }

    /// Moves the bookmark at `source` in a flat list of rows so it lands before row `destination`,
    /// as `List.onMove` reports it. Dropped right under an open folder it goes in that folder,
    /// first; otherwise it follows the row above it, in that row's folder.
    public func moveBookmark(from source: Int, to destination: Int, in lines: [BookmarkLine], window: BrowserWindowState) {
        guard let root = bookmarksParent(in: window), lines.indices.contains(source) else { return }
        let movingID = lines[source].id
        let carried = Set(tree.subtree(of: movingID))
        var above: BookmarkLine?
        for (index, line) in lines.enumerated() where index < destination && !carried.contains(line.id) {
            above = line
        }
        guard let above else {
            move(movingID, to: root, after: nil)
            return
        }
        if above.isOpenFolder {
            move(movingID, to: .folder(itemID: above.id), after: nil)
        } else if let anchor = item(above.id) {
            move(movingID, to: anchor.parent, after: above.id)
        }
    }

    /// Every folder in the window's bookmarks, depth first, with how deep each sits.
    public func bookmarkFolders(in window: BrowserWindowState) -> [(item: Item, depth: Int)] {
        guard let root = bookmarksParent(in: window) else { return [] }
        var result: [(item: Item, depth: Int)] = []
        func walk(_ parent: Parent, depth: Int) {
            for child in children(of: parent) where child.isFolder {
                result.append((child, depth))
                walk(.folder(itemID: child.id), depth: depth + 1)
            }
        }
        walk(root, depth: 0)
        return result
    }

    /// A bookmark folder's colour, or nil for none (`Item.tint`); it syncs.
    public func setTint(_ itemID: UUID, _ tint: String?) {
        guard let owner = owner(ofItem: itemID) else { return }
        perform(owner, "setTint") { try $0.setTint(itemID, tint) }
    }

    /// Moves every folder in the pinned and tabs sections into the bookmarks, whole, at their
    /// end (owner, 2026-12-17: "instead of having folders at all, I think almost everything
    /// should be in bookmarks"). The sidebar and the phone's list keep only tabs; folders are
    /// made, coloured and kept in the bookmarks. Live folders (Shared with You) stay. Run at
    /// launch and after sync brings a folder from an older build; with nothing left to move it
    /// does nothing.
    public func foldFoldersIntoBookmarks() {
        for space in tree.orderedSpaces {
            let root = Parent.bookmarks(spaceID: space.id)
            for section in [Parent.pinned(spaceID: space.id), .tabs(spaceID: space.id)] {
                let folders = children(of: section).filter { $0.isFolder && $0.live == nil }
                guard !folders.isEmpty else { continue }
                let moving = Set(folders.flatMap { tree.subtree(of: $0.id) })
                moveSelectionOff(moving)
                for id in moving { endSession(id) }
                grouped {
                    for folder in folders {
                        move(folder.id, to: root, after: children(of: root).last?.id)
                    }
                }
            }
        }
    }

    /// Opens a bookmark in its own row, where it stays as pinned tabs did (owner, 2026-12-18:
    /// "if you happen to go to a tab where it's already in your bookmarks it just opens it
    /// there"), on both apps.
    public func openBookmark(_ itemID: UUID, in window: BrowserWindowState) {
        #if os(macOS)
        // The Mac's sidebar shows no bookmarks: one opens as a tab among the tabs, marked as a
        // bookmark, or goes to the tab already open on it.
        guard let mark = item(itemID), let url = mark.url else { return }
        if let open = openTab(on: url, in: window) {
            select(open, in: window)
        } else {
            _ = open(url: url, in: window, placement: .newTab, title: mark.displayTitle)
        }
        #else
        select(itemID, in: window)
        #endif
    }

    /// A tab among the window's tabs whose page is `url`, as bookmarks compare addresses.
    public func openTab(on url: URL, in window: BrowserWindowState) -> UUID? {
        guard let spaceID = window.spaceID else { return nil }
        let key = Self.bookmarkKey(url)
        return rows(space: spaceID).first { row in
            guard row.section == .tabs, !row.item.isFolder, let page = currentURL(for: row.item) else { return false }
            return Self.bookmarkKey(page) == key
        }?.item.id
    }

    /// Whether `url` is one of the window's bookmarks.
    public func isBookmarked(_ url: URL?, in window: BrowserWindowState) -> Bool {
        guard let url else { return false }
        return bookmark(for: url, in: window) != nil
    }

    /// Moves every pinned tab into the top of its space's bookmarks, in order, pages and all
    /// (owner, 2026-12-18: bookmarks replace pinned tabs, on the Mac and then the phone). Run at
    /// launch; with nothing pinned it does nothing.
    public func foldPinnedIntoBookmarks() {
        for space in tree.orderedSpaces {
            let pinned = children(of: .pinned(spaceID: space.id)).filter { $0.live == nil }
            guard !pinned.isEmpty else { continue }
            var after: UUID?
            grouped {
                for item in pinned {
                    move(item.id, to: .bookmarks(spaceID: space.id), after: after)
                    after = item.id
                }
            }
        }
    }

    /// Whether an item is in the bookmarks rather than the sidebar.
    public func isBookmark(_ itemID: UUID) -> Bool {
        if case .bookmarks = tree.section(of: itemID) { return true }
        return false
    }

    /// The address without its fragment or a trailing slash, so a page counts as bookmarked
    /// however it was reached.
    static func bookmarkKey(_ url: URL) -> String {
        var raw = url.absoluteString
        if let hash = raw.firstIndex(of: "#") { raw = String(raw[..<hash]) }
        while raw.hasSuffix("/") { raw.removeLast() }
        return raw.lowercased()
    }
}
