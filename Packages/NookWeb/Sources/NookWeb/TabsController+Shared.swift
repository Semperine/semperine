// Licensed under GPL-3.0. See LICENSE.
//
//  TabsController+Shared.swift
//  NookWeb
//
//  Shared with You (owner, 2026-12-15: "I constantly click on random stuff for my wife or
//  like map locations… It'd be great if those just stayed down there"): a link opened from
//  another app, Messages, Mail or anything else, becomes a tab in a folder of its own at the
//  end of the space's tabs, newest first, instead of joining today's tabs. It is an ordinary
//  folder in the device-only tabs section, marked by its live source, so it never syncs; the
//  Mac draws it at the sidebar's foot and the phone shows it as a folder at the list's end.
//

import Foundation
import NookTabsCore

extension LiveSource {
    /// The space's Shared with You folder.
    public static let sharedWithYou = LiveSource(rawValue: "sharedWithYou")
}

extension TabsController {
    /// The space's Shared with You folder, if it has one.
    public func sharedFolder(in spaceID: UUID) -> Item? {
        children(of: .tabs(spaceID: spaceID)).first { $0.isFolder && $0.live == .sharedWithYou }
    }

    /// Whether `itemID` sits in a Shared with You folder.
    public func isShared(_ itemID: UUID) -> Bool {
        guard case .folder(let folderID)? = item(itemID)?.parent else { return false }
        return item(folderID)?.live == .sharedWithYou
    }

    /// A link from another app: a tab at the top of Shared with You, selected. A private window
    /// has no such folder; there it is a new tab like any other.
    @discardableResult
    public func openShared(url: URL, in window: BrowserWindowState) -> UUID? {
        guard !window.isIncognito, let spaceID = window.spaceID,
              let folderID = sharedFolder(in: spaceID)?.id ?? createSharedFolder(in: spaceID)
        else { return open(url: url, in: window, placement: .newTab) }
        openFolder(folderID)
        return open(url: url, in: window, placement: .newTab, parent: .folder(itemID: folderID))
    }

    /// Closes every tab in Shared with You, and the folder with them.
    public func clearShared(in spaceID: UUID) {
        guard let folder = sharedFolder(in: spaceID) else { return }
        remove(folder.id)
    }

    private func createSharedFolder(in spaceID: UUID) -> UUID? {
        guard let owner = owner(ofSpace: spaceID) else { return nil }
        let id = UUID()
        let last = children(of: .tabs(spaceID: spaceID)).last?.id
        guard perform(owner, "createFolder", {
            try $0.createFolder(id: id, title: "Shared with You", in: .tabs(spaceID: spaceID), after: last, live: .sharedWithYou)
        }) != nil else { return nil }
        return id
    }
}
