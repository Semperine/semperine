// Licensed under GPL-3.0. See LICENSE.
//
//  TabContextMenu.swift
//  Nook
//
//  Created by Bain Gurley on 2026-09-14.
//

import SwiftUI
import NookTabsCore
import NookWeb

/// Which view shows the tab. The item's section (favorites, pinned, tabs) comes from the tree.
public enum TabMenuContext {
    /// A row in the sidebar outline.
    case sidebar
    /// A favorites tile.
    case favorite
}

/// The one context menu every sidebar tab row and favorites tile uses.
public struct TabContextMenu: View {
    let itemID: UUID
    let context: TabMenuContext

    @Environment(BrowserWindowState.self) private var windowState: BrowserWindowState?
    @Environment(\.tabActions) private var actions

    @Environment(TabsController.self) private var tabs

    public init(
        itemID: UUID,
        context: TabMenuContext
    ) {
        self.itemID = itemID
        self.context = context
    }

    public var body: some View {
        if let windowState, context == .sidebar, case let group = tabs.selectedItems(in: windowState), group.contains(itemID) {
            groupMenu(group, in: windowState)
        } else if let item = tabs.item(itemID) {
            let section = tabs.section(of: itemID)
            Group {
                if !hidesPlacement {
                    placementSection(item, section: section)
                    Divider()
                }
                editSection(item, section: section)
                Divider()
                stateSection(item)
                Divider()
                closeSection(item, section: section)
            }
        }
    }

    // MARK: - Multi-selection

    /// The menu for a row inside a selection of two or more; each action clears the selection.
    @ViewBuilder
    private func groupMenu(_ group: [UUID], in windowState: BrowserWindowState) -> some View {
        let n = group.count
        let spaceID = tabs.spaceID(of: itemID) ?? windowState.spaceID
        // Bookmarks are the pinned tabs now, on both apps (owner, 2026-12-18).
        let loose = group.filter { if case .tabs = tabs.section(of: $0) { true } else { false } }
        let allBookmarked = group.allSatisfy { if case .bookmarks = tabs.section(of: $0) { true } else { false } }
        if allBookmarked {
            Button {
                windowState.multiSelection.clear()
                tabs.unpin(group)
            } label: {
                Label("Remove \(n) from Bookmarks", systemImage: "bookmark.slash")
            }
        } else if let spaceID, !windowState.isIncognito, !loose.isEmpty {
            Button {
                windowState.multiSelection.clear()
                #if os(macOS)
                tabs.moveToBookmarks(loose, in: windowState)
                #else
                tabs.pin(loose, to: .bookmarks(spaceID: spaceID))
                #endif
            } label: {
                Label("Add \(loose.count) Tabs to Bookmarks", systemImage: "bookmark")
            }
        }

        let spaces = tabs.spaces(visibleIn: windowState).filter { $0.id != tabs.agentSpaceID }
        if spaces.count > 1, TabsController.spacesAreSwitchable {
            Menu {
                ForEach(spaces) { space in
                    Button(space.name) {
                        windowState.multiSelection.clear()
                        tabs.move(group, to: .tabs(spaceID: space.id), after: nil)
                    }
                    .disabled(group.allSatisfy { tabs.spaceID(of: $0) == space.id })
                }
            } label: {
                Label("Move \(n) Tabs to Space", systemImage: "arrow.right.square")
            }
        }

        Button {
            windowState.multiSelection.clear()
            let links = group.compactMap { tabs.item($0).flatMap(tabs.currentURL(for:)).map { tabs.blocker.cleanedForSharing($0).absoluteString } }
            actions?.copyToPasteboard(links.joined(separator: "\n"))
        } label: {
            Label("Copy \(n) Links", systemImage: "link")
        }

        Divider()

        Button(role: .destructive) {
            windowState.multiSelection.clear()
            tabs.close(group)
        } label: {
            Label("Close \(n) Tabs", systemImage: "xmark")
        }
    }

    private var spaceID: UUID? {
        tabs.spaceID(of: itemID) ?? windowState?.spaceID
    }

    /// A private tab on the phone has nowhere to go: no pins, favorites, folders or other
    /// spaces there, so Pin, Add to Favorites, the folder items and Move to Space are left out.
    /// Both apps pin again (owner, 2026-12-15: pinned tabs above the line, synced).
    static var allowsPinning: Bool { true }

    private var hidesPlacement: Bool {
        #if os(iOS)
        return tabs.isPrivateItem(itemID)
        #else
        return false
        #endif
    }

    // MARK: - Section 1: Placement

    @ViewBuilder
    private func placementSection(_ item: Item, section: Parent?) -> some View {
        // Bookmarks are the pinned tabs, on both apps (owner, 2026-12-18): a tab moves up into
        // them with its page, and back down to the tabs the same way.
        #if os(macOS)
        // The Mac's bookmarks are behind the sidebar's button (owner, 2026-12-19): a copy of the
        // link goes there and the tab stays, marked; the same item takes it back out.
        if case .tabs = section, let windowState, !windowState.isIncognito, let url = tabs.currentURL(for: item) {
            if tabs.isBookmarked(url, in: windowState) {
                Button {
                    tabs.toggleBookmark(url: url, title: tabs.title(for: item), in: windowState)
                } label: {
                    Label("Remove from Bookmarks", systemImage: "bookmark.slash")
                }
            } else {
                Button {
                    tabs.addBookmark(url: url, title: tabs.title(for: item), in: windowState)
                } label: {
                    Label("Add to Bookmarks", systemImage: "bookmark")
                }
            }
        }
        #else
        if case .tabs = section, let spaceID, windowState?.isIncognito != true {
            Button {
                tabs.pin(itemID, to: .bookmarks(spaceID: spaceID))
            } label: {
                Label("Add to Bookmarks", systemImage: "bookmark")
            }
        }
        #endif
        if case .bookmarks = section {
            Button {
                tabs.unpin(itemID)
            } label: {
                Label("Move to Tabs", systemImage: "arrow.down.to.line")
            }
        }
        if case .pinned = section {
            Button {
                tabs.unpin(itemID)
            } label: {
                Label("Unpin", systemImage: "pin.slash")
            }
        }
        if case .favorites = section {
            Button {
                tabs.unpin(itemID)
            } label: {
                Label("Remove from Favorites", systemImage: "star.slash")
            }
        }

        // No folders among the tabs (owner, 2026-12-17): they are made and kept in the
        // bookmarks, so a tab goes into one of those instead.
        if context != .favorite, let windowState, !windowState.isIncognito, item.url != nil {
            bookmarkFolderMenu(windowState)
        }

        if context != .favorite {
            moveToSpaceMenu
        }
    }

    /// Moves the tab into one of the bookmarks' folders, its page ending, as Move to Bookmarks.
    @ViewBuilder
    private func bookmarkFolderMenu(_ windowState: BrowserWindowState) -> some View {
        let folders = tabs.bookmarkFolders(in: windowState)
        if !folders.isEmpty {
            Menu {
                ForEach(folders, id: \.item.id) { folder in
                    Button {
                        tabs.moveToBookmarks([itemID], in: windowState, parent: .folder(itemID: folder.item.id))
                    } label: {
                        Label {
                            Text(String(repeating: "   ", count: folder.depth) + folder.item.displayTitle)
                        } icon: {
                            Image(systemName: "folder.fill")
                                .foregroundStyle(FolderTint(folder.item)?.color ?? .secondary)
                        }
                    }
                }
            } label: {
                #if os(macOS)
                Label("Add to Bookmarks Folder", systemImage: "folder")
                #else
                Label("Move to Bookmarks Folder", systemImage: "folder")
                #endif
            }
        }
    }

    @ViewBuilder
    private var moveToSpaceMenu: some View {
        let current = tabs.spaceID(of: itemID)
        let spaces = tabs.spaces(visibleIn: windowState)
        if spaces.count > 1, TabsController.spacesAreSwitchable {
            Menu {
                ForEach(spaces) { space in
                    Button {
                        tabs.move(itemID, to: .tabs(spaceID: space.id), after: nil)
                    } label: {
                        Text(space.name)
                    }
                    .disabled(space.id == current)
                }
            } label: {
                Label("Move to Space", systemImage: "arrow.right.square")
            }
        }
    }

    // MARK: - Section 2: Edit

    @ViewBuilder
    private func editSection(_ item: Item, section: Parent?) -> some View {
        // Rename needs the row's inline text field, which only outline rows render.
        if context == .sidebar {
            Button {
                SidebarRenameState.shared.itemID = itemID
            } label: {
                Label("Rename", systemImage: "pencil")
            }
        }

        if let custom = item.customTitle, !custom.isEmpty {
            Button {
                tabs.rename(itemID, nil)
            } label: {
                Label("Reset Tab Name", systemImage: "arrow.uturn.backward")
            }
        }

        Button {
            guard let windowState else { return }
            tabs.duplicate(itemID, in: windowState)
        } label: {
            Label("Duplicate", systemImage: "plus.square.on.square")
        }

        if let url = tabs.currentURL(for: item) {
            Button {
                actions?.copyToPasteboard(tabs.blocker.cleanedForSharing(url).absoluteString)
            } label: {
                Label("Copy Link", systemImage: "link")
            }

            // The phone's menu keeps to the everyday: no Markdown copy there.
            #if !os(iOS)
            Button {
                let title = tabs.title(for: item)
                    .replacingOccurrences(of: "[", with: "\\[").replacingOccurrences(of: "]", with: "\\]")
                actions?.copyToPasteboard("[\(title)](\(tabs.blocker.cleanedForSharing(url).absoluteString))")
            } label: {
                Label("Copy Link as Markdown", systemImage: "link")
            }
            #endif

            Button {
                actions?.share(tabs.blocker.cleanedForSharing(url))
            } label: {
                Label("Share", systemImage: "square.and.arrow.up")
            }
        }

        if tabs.isSynced(itemID) {
            if tabs.hasLeftHome(itemID) {
                Button {
                    tabs.resetToHome(itemID)
                } label: {
                    Label("Reset to Pinned URL", systemImage: "arrow.counterclockwise")
                }

                #if !os(iOS)
                Button {
                    tabs.setHomeToCurrent(itemID)
                } label: {
                    Label("Replace Pinned URL with Current", systemImage: "pin")
                }
                #endif
            }

            Button {
                editHomeURL(item)
            } label: {
                Label("Edit Pinned URL", systemImage: "link.badge.plus")
            }
        }
    }

    private func editHomeURL(_ item: Item) {
        guard let home = item.url else { return }
        actions?.editPinnedURL(url: home, title: tabs.title(for: item)) { newURL in
            tabs.setHome(itemID, url: newURL)
            tabs.resetToHome(itemID)
        }
    }

    // MARK: - Section 3: State

    @ViewBuilder
    private func stateSection(_ item: Item) -> some View {
        let session = tabs.session(for: itemID)
        if let session, session.hasAudioContent || session.isAudioMuted {
            Button {
                session.toggleMute()
            } label: {
                Label(
                    session.isAudioMuted ? "Unmute" : "Mute",
                    systemImage: session.isAudioMuted ? "speaker.wave.2" : "speaker.slash"
                )
            }
        }

        Button {
            tabs.unload(itemID)
        } label: {
            Label("Unload Tab", systemImage: "moon.zzz")
        }
        .disabled(session?.isUnloaded ?? true)

        #if !os(iOS)
        Button {
            tabs.unloadAllHidden()
        } label: {
            Label("Unload All Inactive Tabs", systemImage: "moon.zzz.fill")
        }
        #endif
    }

    // MARK: - Section 4: Close

    @ViewBuilder
    private func closeSection(_ item: Item, section: Parent?) -> some View {
        Button(role: .destructive) {
            #if os(iOS)
            // A bookmark keeps its row; a pinned tab goes everywhere, as asked on 2026-12-17.
            if case .bookmarks = section { tabs.closeAsking(itemID) } else { tabs.closeEverywhereAsking(itemID) }
            #else
            tabs.closeAsking(itemID)
            #endif
        } label: {
            Label("Close Tab", systemImage: "xmark")
        }
        .keyboardShortcut("w", modifiers: .command)

        // On the phone Close Tab already removes a pinned tab.
        #if !os(iOS)
        if case .pinned = section {
            Button(role: .destructive) {
                tabs.remove(itemID)
            } label: {
                Label("Remove", systemImage: "trash")
            }
        }
        #endif
        // Close Tab only ends a bookmark's page; this deletes the bookmark, on every device.
        if case .bookmarks = section {
            Button(role: .destructive) {
                tabs.remove(itemID)
            } label: {
                Label("Delete Bookmark", systemImage: "trash")
            }
        }

        // Close others / below apply to the tabs section, where closing removes items. Each
        // closed tab takes its trail with it; this tab's own children stay.
        if context == .sidebar, case .tabs = section {
            let siblings = tabs.children(of: item.parent).filter { !$0.isFolder }
            if siblings.contains(where: { $0.id != itemID }) {
                Button {
                    siblings.map(\.id).filter { $0 != itemID }.forEach(tabs.remove)
                } label: {
                    Label("Close Other Tabs", systemImage: "xmark.circle")
                }
            }

            if let position = siblings.firstIndex(where: { $0.id == itemID }), position > 0 {
                Button {
                    siblings[..<position].map(\.id).forEach(tabs.remove)
                } label: {
                    Label("Close All Above", systemImage: "arrow.up.to.line")
                }
            }

            if let position = siblings.firstIndex(where: { $0.id == itemID }), position + 1 < siblings.count {
                Button {
                    siblings[(position + 1)...].map(\.id).forEach(tabs.remove)
                } label: {
                    Label("Close All Below", systemImage: "arrow.down.to.line")
                }
            }
        }
    }
}
