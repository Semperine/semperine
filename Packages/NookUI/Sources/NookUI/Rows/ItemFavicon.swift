// Licensed under GPL-3.0. See LICENSE.
//
//  ItemFavicon.swift
//  NookUI
//
//  The favicon every row and tile draws, and the inline-rename state the rows and the
//  context menu share.
//

import SwiftUI
import NookTabsCore
import NookWeb

// MARK: - Rename State

/// The row being renamed inline. Shared so a context menu can start a rename on its row.
@MainActor
@Observable
final class SidebarRenameState {
    static let shared = SidebarRenameState()
    var itemID: UUID?
}

extension TabsController {
    /// Creates a "New Folder" under `parent` after `after` and starts renaming it inline.
    public func createFolderForRename(in parent: Parent, after: UUID?) {
        guard let folderID = createFolder(title: "New Folder", in: parent, after: after) else { return }
        if case .folder(let outer) = parent { openFolder(outer) }
        SidebarRenameState.shared.itemID = folderID
    }
}

// MARK: - Favicon

/// A row or tile favicon: the live page's, else the cached one for the item's host, else a globe.
public struct ItemFavicon: View {
    let item: Item
    let session: PageSession?
    @State private var cached: Image?

    public init(item: Item, session: PageSession?) {
        self.item = item
        self.session = session
    }

    public var body: some View {
        icon
            // Keyed on the session too: closing a pinned tab or favorite ends its page but keeps
            // the row, and the cached icon must be loaded then.
            .task(id: "\(item.url.flatMap(FaviconCache.key) ?? "")|\(session == nil)") {
                session?.ensureFaviconLoaded()
                guard let url = item.url, let host = FaviconCache.key(for: url) else { return }
                if let image = await FaviconCache.shared.cachedImage(for: host) {
                    cached = Image(platformImage: image)
                    return
                }
                // A saved tab that has not been opened: fetch its site's icon once, quietly.
                guard session == nil, await FaviconWarmer.shared.warm(url),
                      let image = await FaviconCache.shared.cachedImage(for: host) else { return }
                cached = Image(platformImage: image)
            }
    }

    private var memoryImage: Image? {
        guard let url = item.url, let host = FaviconCache.key(for: url) else { return nil }
        return FaviconCache.shared.swiftUIImage(for: host)
    }

    @ViewBuilder private var icon: some View {
        // The memory cache is read at once too, so a row drawn afresh (a folding section's
        // rows) shows its icon from the first frame rather than a globe until the task runs.
        if let image = session?.favicon ?? cached ?? memoryImage {
            image.resizable().scaledToFit()
        } else {
            #if os(iOS)
            // The app's own drawn globe in grey, as This Page's and Settings' row glyphs are
            // (owner, 2026-12-15: icons in the tab list to match them); it was the system's
            // white globe.
            Image(decorative: "Icons/globe", bundle: .main)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .foregroundStyle(.secondary)
            #else
            Image(systemName: "globe").resizable().scaledToFit()
            #endif
        }
    }
}
