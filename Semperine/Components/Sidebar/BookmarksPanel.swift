// Licensed under GPL-3.0. See LICENSE.
//
//  BookmarksPanel.swift
//
//  The space's bookmarks in a panel beside the sidebar, from the bookmark button in the
//  sidebar's top row or ⌘B (owner, 2026-12-17: back from the dropdown, which was "a bit too
//  small… almost kind of like unhelpful to have the list be like five links tall"): links and
//  folders that sync but are never tabs. A click opens one in a new tab; a folder opens in place.
//  The search field under the title narrows every bookmark, folders' too (owner, 2026-12-17:
//  "Bookmarks needs to be searchable"). Rows and folders drag to a new place: the top of a row
//  puts it above, the bottom below, the middle of a folder into it. Plain rows in a scroll, not
//  a `List`: AppKit's table reused its cells as a big folder opened, so rows flickered and
//  favicons showed on the wrong rows. Rename and New Folder edit them. ⇧⌘B, or the button in the header, bookmarks the page in front. A tab dragged from the
//  sidebar onto the top row's button or the panel's header moves into the bookmarks.
//

import AppKit
import SwiftUI
import NookDesign
import NookTabsCore
import NookUI
import NookWeb

struct BookmarksPopover: View {
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(TabsController.self) private var tabs

    /// The tallest it may be: the sidebar's height, so a full list lines up with it top and bottom.
    var maxHeight: CGFloat = 600
    var width: CGFloat = BookmarksOverlay.width

    @State private var expanded: Set<UUID> = []
    @State private var query = ""
    @FocusState private var searchFocused: Bool
    /// Where a dragged row would land, drawn as a line or a lit folder.
    @State private var dropPlace: BookmarkDropPlace?
    @State private var hovered: UUID?
    /// The row whose trailing button the pointer is on; the button shows only then (owner, 2026-12-14).
    @State private var buttonHovered: UUID?
    @State private var renaming: UUID?
    @State private var renameText = ""
    @FocusState private var renameFocused: Bool

    private struct Line: Identifiable {
        let item: Item
        let depth: Int
        /// The folders it sits in, shown while searching.
        var folder: String? = nil
        var id: UUID { item.id }
    }

    private var isSearching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    private var lines: [Line] {
        guard let root = tabs.bookmarksParent(in: windowState) else { return [] }
        if isSearching {
            // Every bookmark, in folders too, with every typed word in its title, address or
            // folder's name.
            let words = query.lowercased().split(separator: " ").map(String.init)
            var out: [Line] = []
            func walk(_ parent: Parent, _ path: [String]) {
                for item in tabs.children(of: parent) {
                    if item.isFolder {
                        // A folder's colour is searchable too, so "red" finds what is tagged red.
                        walk(.folder(itemID: item.id), path + [title(item)] + [FolderTint(item)?.name].compactMap { $0 })
                    } else {
                        let haystack = ([title(item), item.url?.absoluteString ?? ""] + path).joined(separator: " ").lowercased()
                        if words.allSatisfy(haystack.contains) {
                            out.append(Line(item: item, depth: 0, folder: path.isEmpty ? nil : path.joined(separator: " / ")))
                        }
                    }
                }
            }
            walk(root, [])
            return out
        }
        var out: [Line] = []
        func walk(_ parent: Parent, _ depth: Int) {
            for item in tabs.children(of: parent) {
                out.append(Line(item: item, depth: depth))
                if item.isFolder, expanded.contains(item.id) { walk(.folder(itemID: item.id), depth + 1) }
            }
        }
        walk(root, 0)
        return out
    }

    private var session: PageSession? { tabs.selectedSession(in: windowState) }

    @ObservedObject private var dragSession = NookDragSessionManager.shared

    var body: some View {
        let lines = lines
        let zone = windowState.spaceID.map { DropZoneID.target(.bookmarks(spaceID: $0)) }
        VStack(alignment: .leading, spacing: 0) {
            // The empty note only when there are no bookmarks at all: a search with no match keeps
            // the list (and the field the typing is in).
            let hasAny = tabs.bookmarksParent(in: windowState).map { !tabs.children(of: $0).isEmpty } ?? false
            if !hasAny {
                header
                Text("No bookmarks yet. Press ⇧⌘B to bookmark the page you're on, or right-click a folder or pinned tab and choose Move to Bookmarks.")
                    .font(NookDesign.Font.bodyRegular)
                    .foregroundStyle(.secondary)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, NookDesign.Spacing.xxl)
                    .padding(.bottom, NookDesign.Spacing.xxl)
            } else {
                ScrollView(.vertical) {
                    VStack(spacing: 2) {
                        ForEach(lines) { line in
                            row(line)
                                .overlay(alignment: .top) { dropLine(line, edge: .top) }
                                .overlay(alignment: .bottom) { dropLine(line, edge: .bottom) }
                                .onDrag { NSItemProvider(object: line.id.uuidString as NSString) }
                                .onDrop(of: [.plainText], delegate: BookmarkRowDrop(
                                    id: line.id, isFolder: line.item.isFolder, height: Self.rowHeight,
                                    enabled: !isSearching, place: $dropPlace,
                                    perform: { land($0, at: $1) }))
                                .transition(.opacity)
                        }
                        if lines.isEmpty {
                            Text("No bookmarks match.")
                                .font(NookDesign.Font.bodyRegular)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, NookDesign.Spacing.lg)
                                .padding(.vertical, NookDesign.Spacing.md)
                        }
                    }
                    .padding(.horizontal, NookDesign.Spacing.md)
                    .padding(.bottom, NookDesign.Spacing.md)
                }
                .scrollIndicators(.never)
                // The rows scroll under the header, blurred by the system's soft edge (owner,
                // 2026-12-13: they ran into the title).
                .nookScrollHeader { header }
                // As tall as its rows and the header, up to the sidebar's height.
                .frame(height: max(120, min(maxHeight, CGFloat(max(lines.count, 1)) * (Self.rowHeight + 2) + NookDesign.Spacing.md + Self.headerHeight)))
            }
        }
        .frame(width: width)
        // A tab dragged over the panel lights its edge; dropped on the header it moves in.
        .overlay {
            if let zone, dragSession.isDragging, dragSession.activeZone == zone {
                NookDesign.Radius.shape(NookDesign.Radius.xl)
                    .strokeBorder(NookDesign.Surface.accent, lineWidth: 2)
            }
        }
        // The sidebar's colour, as the phone's list is the bar's: it belongs to the sidebar, and
        // the raised card vanished into the page in both appearances (white on white in light).
        .background(NookDesign.Surface.ground)
        .clipShape(NookDesign.Radius.shape(NookDesign.Radius.xl))
        .foregroundStyle(NookDesign.Surface.ink)
    }

    /// The header's height, which the list makes room for.
    static let headerHeight: CGFloat = 104
    /// As tall as History's rows (owner, 2026-12-13: the phone's manner on every surface).
    static let rowHeight: CGFloat = 54

    @ViewBuilder
    private var header: some View {
        if let spaceID = windowState.spaceID {
            NookDropZoneHostView(zoneID: .target(.bookmarks(spaceID: spaceID)), manager: dragSession,
                                 onDrop: { BookmarksDrop.land($0, tabs: tabs, window: windowState) }) { headerContent }
        } else {
            headerContent
        }
    }

    private var headerContent: some View {
        VStack(spacing: NookDesign.Spacing.md) {
            titleRow
            searchField
        }
        .padding(.top, NookDesign.Spacing.lg)
        .padding(.bottom, NookDesign.Spacing.md)
        .frame(height: Self.headerHeight)
    }

    /// A capsule as the History page's: a glyph, the field, and a clear button while typing.
    private var searchField: some View {
        HStack(spacing: NookDesign.Spacing.sm) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
            TextField("Search Bookmarks", text: $query)
                .textFieldStyle(.plain)
                .font(NookDesign.Font.body)
                .focused($searchFocused)
                .onSubmit {
                    if let first = lines.first(where: { !$0.item.isFolder }) { activate(first.item) }
                }
                .onExitCommand {
                    if isSearching { query = "" } else { windowState.isBookmarksVisible = false }
                }
            if isSearching {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .help("Clear")
            }
        }
        .padding(.horizontal, NookDesign.Spacing.md)
        .frame(height: 36)
        .background(NookDesign.Surface.fillPressed, in: Capsule())
        .padding(.horizontal, NookDesign.Spacing.lg)
        // Ready to type the moment the panel opens.
        .onAppear { DispatchQueue.main.async { searchFocused = true } }
    }

    private var titleRow: some View {
        HStack(spacing: NookDesign.Spacing.md) {
            Text("Bookmarks")
                .font(NookDesign.Font.titleLarge)
            Spacer(minLength: 0)
            // Round buttons, as This Page's header and the phone's sheets.
            BookmarksCircle(symbol: "folder.badge.plus", label: "New Folder") {
                if let id = tabs.newBookmarkFolder(in: windowState) { startRename(id, fresh: true) }
            }
            if let session {
                let marked = tabs.bookmark(for: session.url, in: windowState) != nil
                BookmarksCircle(symbol: marked ? "bookmark.fill" : "bookmark",
                                label: marked ? "Remove Bookmark (⇧⌘B)" : "Bookmark This Page (⇧⌘B)",
                                lit: marked) {
                    browserManager.toggleBookmarkForCurrentPage()
                }
            }
        }
        .padding(.leading, NookDesign.Spacing.xxl)
        .padding(.trailing, NookDesign.Spacing.lg)
        .frame(height: 30)
    }

    private func row(_ line: Line) -> some View {
        let item = line.item
        return HStack(spacing: NookDesign.Spacing.lg) {
            Group {
                if item.isFolder {
                    let tint = FolderTint(item)
                    Image(systemName: expanded.contains(item.id) || tint != nil ? "folder.fill" : "folder")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(tint.map { AnyShapeStyle($0.color) } ?? AnyShapeStyle(.secondary))
                } else {
                    ItemFavicon(item: item, session: nil)
                        .frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
                        .clipShape(NookDesign.Radius.shape(NookDesign.Radius.xs))
                }
            }
            .frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                if renaming == item.id {
                    TextField("New Folder", text: $renameText)
                        .textFieldStyle(.plain)
                        .font(NookDesign.Tab.font)
                        .focused($renameFocused)
                        .onSubmit { commitRename() }
                        .onExitCommand { renaming = nil }
                        .onChange(of: renameFocused) { _, focused in if !focused { commitRename() } }
                } else {
                    Text(title(item))
                        .font(NookDesign.Tab.font)
                        .lineLimit(1)
                }
                if !item.isFolder, let host = item.url?.host() {
                    let site = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
                    Text(line.folder.map { "\($0) · \(site)" } ?? site)
                        .font(NookDesign.Font.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if renaming != item.id {
                // A folder's count, or nothing for a bookmark, rests where the row's button is.
                ZStack(alignment: .trailing) {
                    if item.isFolder {
                        Text("\(tabs.children(of: .folder(itemID: item.id)).count)")
                            .font(NookDesign.Font.caption)
                            .foregroundStyle(.tertiary)
                            .monospacedDigit()
                            .opacity(buttonHovered == item.id ? 0 : 1)
                    }
                    trailingButton(item)
                }
            }
            if item.isFolder {
                Image(systemName: expanded.contains(item.id) ? "chevron.down" : "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.leading, NookDesign.Spacing.lg + CGFloat(line.depth) * NookDesign.Spacing.xxl)
        .padding(.trailing, NookDesign.Spacing.lg)
        .frame(height: Self.rowHeight)
        .background(rowFill(item), in: NookDesign.Radius.shape(NookDesign.Radius.lg))
        .contentShape(Rectangle())
        .onHover { hovered = $0 ? item.id : (hovered == item.id ? nil : hovered) }
        .onTapGesture { if renaming != item.id { activate(item) } }
        .help(item.url?.absoluteString ?? "")
        .contextMenu { rowMenu(item) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(item.isFolder ? "Folder" : "Opens in a new tab")
        .accessibilityAction { activate(item) }
    }

    /// A bookmark's Remove, or a folder's menu. Drawn only while the pointer is on its spot,
    /// not anywhere on the row, and at once, as a tab's close button.
    @ViewBuilder
    private func trailingButton(_ item: Item) -> some View {
        let shown = buttonHovered == item.id
        Group {
            if item.isFolder {
                Menu { rowMenu(item) } label: {
                    Image(systemName: "ellipsis")
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(NookIconButtonStyle(size: Self.rowHeight, radius: NookDesign.Radius.lg))
                .help("More")
            } else {
                Button { tabs.remove(item.id) } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(NookIconButtonStyle(size: Self.rowHeight, radius: NookDesign.Radius.lg))
                .help("Remove from Bookmarks")
            }
        }
        .opacity(shown ? 1 : 0)
        .contentShape(Rectangle())
        // The row's full height, in its hover plate's corners (owner, 2026-12-14: as a tab's
        // close button). A bookmark's Remove reaches the row's right edge; a folder's menu
        // stops at its chevron.
        .padding(.trailing, item.isFolder ? 0 : -NookDesign.Spacing.lg)
        .accessibilityHidden(true)
        .onHover { hovering in
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) {
                buttonHovered = hovering ? item.id : (buttonHovered == item.id ? nil : buttonHovered)
            }
        }
    }

    @ViewBuilder
    private func rowMenu(_ item: Item) -> some View {
            if !item.isFolder, let url = item.url {
                Button("Open in New Tab") { activate(item) }
                Button("Copy Link") {
                    let pasteboard = NSPasteboard.general
                    pasteboard.clearContents()
                    pasteboard.setString(browserManager.contentBlockerManager.cleanedForSharing(url).absoluteString, forType: .string)
                }
                Divider()
            }
            Button("Rename…") { startRename(item.id) }
            if item.isFolder {
                FolderTintMenu(current: FolderTint(item)) { tabs.setTint(item.id, $0?.rawValue) }
                Button("New Folder Inside") {
                    if let id = tabs.newBookmarkFolder(in: windowState, parent: .folder(itemID: item.id)) {
                        expanded.insert(item.id)
                        startRename(id, fresh: true)
                    }
                }
                Button("Ungroup") { tabs.ungroupBookmarkFolder(item.id) }
            }
            Divider()
            Button("Remove") { tabs.remove(item.id) }
    }

    /// The hover plate, or the accent's tint on a folder a row is being dropped into.
    private func rowFill(_ item: Item) -> AnyShapeStyle {
        if dropPlace == .into(item.id) { return AnyShapeStyle(NookDesign.Surface.accent.opacity(0.18)) }
        return hovered == item.id ? AnyShapeStyle(NookDesign.Surface.fill) : AnyShapeStyle(Color.clear)
    }

    /// The accent line where a dragged row would land, above or below this one.
    @ViewBuilder
    private func dropLine(_ line: Line, edge: VerticalEdge) -> some View {
        if dropPlace == (edge == .top ? .above(line.id) : .below(line.id)) {
            Capsule().fill(NookDesign.Surface.accent).frame(height: 2)
                .padding(.leading, NookDesign.Spacing.lg + CGFloat(line.depth) * NookDesign.Spacing.xxl)
                .offset(y: edge == .top ? -2 : 2)
                .allowsHitTesting(false)
        }
    }

    /// A bookmark, or a tab from the sidebar (with the rest of its selection), dropped beside or
    /// into a row.
    private func land(_ id: UUID, at place: BookmarkDropPlace) {
        let target = place.id
        guard id != target, let targetItem = tabs.item(target), tabs.item(id) != nil else { return }
        let parent: Parent
        let after: UUID?
        let before: UUID?
        switch place {
        case .into(let folder):
            parent = .folder(itemID: folder)
            after = tabs.children(of: parent).last(where: { $0.id != id })?.id
            before = nil
        case .below:
            parent = targetItem.parent
            after = target
            let siblings = tabs.children(of: parent).map(\.id).filter { $0 != id }
            before = siblings.firstIndex(of: target).flatMap { $0 + 1 < siblings.count ? siblings[$0 + 1] : nil }
        case .above:
            parent = targetItem.parent
            let siblings = tabs.children(of: parent).map(\.id).filter { $0 != id }
            after = siblings.firstIndex(of: target).flatMap { $0 > 0 ? siblings[$0 - 1] : nil }
            before = target
        }
        withAnimation(NookDesign.Motion.fold) {
            if tabs.isBookmark(id) {
                // A folder never goes into itself or a folder inside it.
                guard !tabs.tree.subtree(of: id).contains(target) else { return }
                tabs.move(id, to: parent, after: after)
            } else {
                let group = tabs.selectedItems(in: windowState)
                let ids = group.contains(id) ? group : [id]
                tabs.moveToBookmarks(ids, in: windowState, parent: parent, before: before)
                if group.contains(id) { windowState.multiSelection.clear() }
            }
            if case .into(let folder) = place { expanded.insert(folder) }
        }
    }

    private func activate(_ item: Item) {
        if item.isFolder {
            // Quick but smooth, as every folder (owner, 2026-12-15).
            withAnimation(NookDesign.Motion.fold) {
                if expanded.contains(item.id) { expanded.remove(item.id) } else { expanded.insert(item.id) }
            }
        } else {
            tabs.openBookmark(item.id, in: windowState)
            windowState.isBookmarksVisible = false
            windowState.commandPalette?.close()
        }
    }

    private func title(_ item: Item) -> String {
        let title = item.displayTitle
        if !title.isEmpty { return title }
        return item.url?.host() ?? (item.isFolder ? "Folder" : "Bookmark")
    }

    /// A new folder starts with an empty field, so what is typed is its name.
    private func startRename(_ id: UUID, fresh: Bool = false) {
        guard let item = tabs.item(id) else { return }
        renameText = fresh ? "" : title(item)
        renaming = id
        DispatchQueue.main.async { renameFocused = true }
    }

    private func commitRename() {
        guard let id = renaming else { return }
        renaming = nil
        let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != tabs.item(id).map(title) else { return }
        tabs.rename(id, name)
    }
}

/// Where a dragged row lands: above or below a row, or into a folder.
enum BookmarkDropPlace: Equatable {
    case above(UUID), below(UUID), into(UUID)
    var id: UUID {
        switch self { case .above(let id), .below(let id), .into(let id): id }
    }
}

/// A row's drop: its top part puts the row above it, its bottom part below; a folder's middle
/// takes it in.
private struct BookmarkRowDrop: DropDelegate {
    let id: UUID
    let isFolder: Bool
    let height: CGFloat
    let enabled: Bool
    @Binding var place: BookmarkDropPlace?
    let perform: (UUID, BookmarkDropPlace) -> Void

    private func spot(_ info: DropInfo) -> BookmarkDropPlace {
        let y = info.location.y
        if isFolder {
            if y < height * 0.25 { return .above(id) }
            if y > height * 0.75 { return .below(id) }
            return .into(id)
        }
        return y < height / 2 ? .above(id) : .below(id)
    }

    func validateDrop(info: DropInfo) -> Bool { enabled && info.hasItemsConforming(to: [.plainText]) }
    func dropEntered(info: DropInfo) { place = spot(info) }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        place = spot(info)
        return DropProposal(operation: .move)
    }
    func dropExited(info: DropInfo) { if place?.id == id { place = nil } }

    func performDrop(info: DropInfo) -> Bool {
        let landing = spot(info)
        place = nil
        guard let provider = info.itemProviders(for: [.plainText]).first else { return false }
        _ = provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let text = object as? String, let moving = UUID(uuidString: text) else { return }
            DispatchQueue.main.async { perform(moving, landing) }
        }
        return true
    }
}

/// A round button in the list's header: a filled circle, a bold glyph; lit in the accent when on.
private struct BookmarksCircle: View {
    let symbol: String
    let label: String
    var lit = false
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(lit ? AnyShapeStyle(NookDesign.Surface.accent) : AnyShapeStyle(isHovering ? .primary : .secondary))
                .frame(width: 30, height: 30)
                .background(NookDesign.Surface.fillPressed, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Where the sidebar is while the bookmarks list is open, so the list can stand beside it.
struct BookmarksAnchorKey: PreferenceKey {
    static var defaultValue: Anchor<CGRect>?
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

/// The bookmarks list beside the sidebar, in the window rather than a popover (owner,
/// 2026-12-13): its top is the sidebar's top and a full list is the sidebar's height; it goes the
/// moment the sidebar does, and the hover sidebar stays open while the pointer is over it.
struct BookmarksOverlay: View {
    let anchor: Anchor<CGRect>?
    static let width: CGFloat = 400
    static let gap: CGFloat = NookDesign.Spacing.sm

    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.nookSettings) private var nookSettings
    @State private var clicks = OutsideClicks()

    /// When a click outside last closed the list, so the Bookmarks row it landed on does not
    /// open it again.
    @MainActor static var closedByClick: Date?

    /// A click anywhere outside the list, on the page or the sidebar, closes it and still does
    /// what it would have (owner, 2026-12-13).
    private final class OutsideClicks {
        var frame: CGRect = .zero
        var monitor: Any?

        @MainActor func start(_ windowState: BrowserWindowState) {
            stop()
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self, weak windowState] event in
                guard let self, let windowState, windowState.isBookmarksVisible,
                      let window = event.window, window === windowState.window else { return event }
                let height = window.contentView?.bounds.height ?? window.frame.height
                let point = CGPoint(x: event.locationInWindow.x, y: height - event.locationInWindow.y)
                if !self.frame.contains(point) {
                    BookmarksOverlay.closedByClick = Date()
                    windowState.isBookmarksVisible = false
                }
                return event
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }

    var body: some View {
        GeometryReader { proxy in
            if windowState.isBookmarksVisible, !windowState.isIncognito, let anchor {
                let sidebar = proxy[anchor]
                // The floating sidebar's own top and bottom; a docked one reaches the window's
                // edges, so the list keeps the page frame's inset from them.
                let top = max(sidebar.minY, NookDesign.Spacing.md)
                let bottom = min(sidebar.maxY, proxy.size.height - NookDesign.Spacing.md)
                let onLeft = nookSettings.sidebarPosition == .left
                ZStack(alignment: .topLeading) {
                    BookmarksPopover(maxHeight: bottom - top)
                        .environmentObject(browserManager)
                        .environment(windowState)
                        .environment(browserManager.tabs)
                        .nookFloatingSurface(in: NookDesign.Radius.shape(NookDesign.Radius.xl))
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { clicks.frame = $0 }
                        .offset(x: onLeft ? sidebar.maxX + Self.gap : sidebar.minX - Self.gap - Self.width,
                                y: top)
                        .onExitCommand { windowState.isBookmarksVisible = false }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .transition(.opacity)
                .onAppear { clicks.start(windowState) }
                .onDisappear { clicks.stop() }
            }
        }
        // Fades in and out smooth but quick, as the sidebar slides (owner, 2026-12-14: at once
        // felt abrupt for it).
        .animation(NookDesign.Motion.standard, value: windowState.isBookmarksVisible)
        .ignoresSafeArea()
    }
}


/// Tabs dragged from the sidebar into the bookmarks, with the rest of a multi-selection.
enum BookmarksDrop {
    @MainActor static func land(_ id: UUID, tabs: TabsController, window: BrowserWindowState) {
        let group = tabs.selectedItems(in: window)
        let ids = group.contains(id) ? group : [id]
        tabs.moveToBookmarks(ids, in: window)
        if group.contains(id) { window.multiSelection.clear() }
    }
}

/// The bookmark button in the sidebar's top row, beside New Tab: opens the panel, lit while it
/// is open, and takes tabs dragged onto it.
struct SidebarBookmarksButton: View {
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(TabsController.self) private var tabs
    @ObservedObject private var dragSession = NookDragSessionManager.shared

    var body: some View {
        if let spaceID = windowState.spaceID, !windowState.isIncognito {
            let zone = DropZoneID.target(.bookmarks(spaceID: spaceID))
            let targeted = dragSession.isDragging && dragSession.activeZone == zone
            NookDropZoneHostView(zoneID: zone, manager: dragSession,
                                 onDrop: { BookmarksDrop.land($0, tabs: tabs, window: windowState) }) {
                // Lit in the accent while the page in front is one of the bookmarks (owner,
                // 2026-12-19: "when you have a tab open that's a bookmark… the bookmark icon is
                // highlighted").
                let current = tabs.selectedItemID(in: windowState).flatMap { tabs.item($0) }.flatMap { tabs.currentURL(for: $0) }
                let marked = tabs.isBookmarked(current, in: windowState)
                let button = Button("Bookmarks", systemImage: windowState.isBookmarksVisible || targeted || marked ? "bookmark.fill" : "bookmark") {
                    // The mouse-down outside the panel already closed it; this click should not reopen it.
                    if let closed = BookmarksOverlay.closedByClick, Date().timeIntervalSince(closed) < 0.6 { return }
                    windowState.isBookmarksVisible.toggle()
                }
                .nookSidebarIconButtons()
                .help("Bookmarks (⌘B)")
                if targeted || marked { button.foregroundStyle(NookDesign.Surface.accent) } else { button }
            }
        }
    }
}
