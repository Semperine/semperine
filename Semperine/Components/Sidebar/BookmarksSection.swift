// Licensed under GPL-3.0. See LICENSE.
//
//  BookmarksSection.swift
//
//  The space's bookmarks as a tab-shaped dropdown at the top of the sidebar, under the address
//  (owner, 2026-12-15: "bookmarks as a tab-shaped dropdown that stays up top"): links and
//  folders that sync like favorites but are never tabs. A click opens one in a new tab; a folder
//  opens in place. Rows drag to a new place (onto a folder puts them in it); Rename and
//  New Folder edit them. ⇧⌘B, or the header's button, bookmarks the page in front; ⌘B folds it.
//

import AppKit
import SwiftUI
import NookDesign
import NookTabsCore
import NookUI
import NookWeb

struct BookmarksSection: View {
    let spaceID: UUID

    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(TabsController.self) private var tabs

    @State private var expanded: Set<UUID> = []
    @State private var hovered: UUID?
    /// The row whose trailing button the pointer is on; the button shows only then (owner, 2026-12-14).
    @State private var buttonHovered: UUID?
    @State private var renaming: UUID?
    @State private var renameText = ""
    @FocusState private var renameFocused: Bool
    /// The row a dragged bookmark is over: a line above it, or a folder's plate.
    @State private var dropTarget: UUID?

    /// Rows shown before the list scrolls inside the section.
    private static let visibleRows = 5
    private static var rowHeight: CGFloat { NookDesign.Tab.height }

    private struct Line: Identifiable {
        let item: Item
        let depth: Int
        var id: UUID { item.id }
    }

    private var lines: [Line] {
        var out: [Line] = []
        func walk(_ parent: Parent, _ depth: Int) {
            for item in tabs.children(of: parent) {
                out.append(Line(item: item, depth: depth))
                if item.isFolder, expanded.contains(item.id) { walk(.folder(itemID: item.id), depth + 1) }
            }
        }
        walk(.bookmarks(spaceID: spaceID), 0)
        return out
    }

    private var session: PageSession? { tabs.selectedSession(in: windowState) }

    var body: some View {
        let lines = lines
        let count = tabs.children(of: .bookmarks(spaceID: spaceID)).count
        let isOpen = windowState.isBookmarksVisible
        // Just the dropdown (owner, 2026-12-15: "Dont like the hover stuff on bookmarks"): New
        // Folder and Bookmark This Page are in its right-click menu, and ⇧⌘B.
        SidebarTabDropdown(title: "Bookmarks", symbol: "bookmark", count: count, isOpen: isOpen, toggle: {
            withAnimation(NookDesign.Motion.fold) { windowState.isBookmarksVisible.toggle() }
        }, actions: [
            ("New Folder", newFolder),
            ("Bookmark This Page", { browserManager.toggleBookmarkForCurrentPage() }),
        ], dropZone: .target(.bookmarks(spaceID: spaceID)), onDrop: { id in
            landTabs(id)
        }) {
            if lines.isEmpty {
                Text("Press ⇧⌘B to bookmark the page you're on.")
                    .font(NookDesign.Font.allo(13, weight: .medium))
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, NookDesign.Spacing.rowPadding)
                    .padding(.vertical, NookDesign.Spacing.sm)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                // Plain rows, not a List: AppKit's table insets them past the tabs' edge.
                ScrollView(.vertical) {
                    VStack(spacing: 0) {
                        ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                            row(line)
                                .padding(.vertical, NookDesign.Tab.verticalInset)
                                .draggable(line.id.uuidString)
                                .dropDestination(for: String.self) { ids, _ in
                                    drop(ids.first, on: index, in: lines)
                                } isTargeted: { targeted in
                                    dropTarget = targeted ? line.id : (dropTarget == line.id ? nil : dropTarget)
                                }
                                .overlay(alignment: .top) {
                                    if dropTarget == line.id, !line.item.isFolder {
                                        Capsule().fill(NookDesign.Surface.accent).frame(height: 2)
                                            .padding(.horizontal, NookDesign.Spacing.rowPadding)
                                            .offset(y: -1)
                                    }
                                }
                        }
                    }
                }
                .scrollIndicators(.never)
                .frame(height: CGFloat(min(lines.count, Self.visibleRows)) * NookDesign.Tab.stride)
            }
        }
    }

    private func row(_ line: Line) -> some View {
        let item = line.item
        return HStack(spacing: NookDesign.Spacing.md) {
            Group {
                if item.isFolder {
                    Image(systemName: expanded.contains(item.id) ? "folder.fill" : "folder")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.secondary)
                } else {
                    ItemFavicon(item: item, session: nil)
                        .frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
                        .clipShape(NookDesign.Radius.shape(NookDesign.Radius.xs))
                }
            }
            .frame(width: NookDesign.Size.favicon)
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
                    .opacity(hovered == item.id ? 1 : NookDesign.Tab.restingTitleOpacity)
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
                            .padding(.trailing, NookDesign.Spacing.rowPadding)
                    }
                    trailingButton(item)
                }
            }
        }
        .padding(.leading, NookDesign.Spacing.rowPadding + CGFloat(line.depth) * NookDesign.Spacing.xl)
        .frame(height: Self.rowHeight)
        .contentShape(Rectangle())
        .nookTabSurface(selected: false, hovered: hovered == item.id || (item.isFolder && dropTarget == item.id))
        .onHover { hovered = $0 ? item.id : (hovered == item.id ? nil : hovered) }
        .onTapGesture { if renaming != item.id { activate(item) } }
        .help(item.url?.absoluteString ?? "")
        .contextMenu { rowMenu(item) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(item.isFolder ? "Folder" : "Opens in a new tab")
        .accessibilityAction { activate(item) }
    }

    /// A bookmark's Remove, or a folder's menu: a square the row's full height at its right
    /// end, drawn only while the pointer is on it, as a tab's close button.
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
                .buttonStyle(NookIconButtonStyle(size: Self.rowHeight, radius: NookDesign.Tab.radius))
                .help("More")
            } else {
                Button { tabs.remove(item.id) } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(NookIconButtonStyle(size: Self.rowHeight, radius: NookDesign.Tab.radius))
                .help("Remove from Bookmarks")
            }
        }
        .opacity(shown ? 1 : 0)
        .contentShape(Rectangle())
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
            Button("Ungroup") { tabs.ungroupBookmarkFolder(item.id) }
        }
        Button("New Folder", action: newFolder)
        Divider()
        Button("Remove") { tabs.remove(item.id) }
    }

    /// A folder at the top of the bookmarks, its name field ready to type in.
    private func newFolder() {
        if !windowState.isBookmarksVisible { windowState.isBookmarksVisible = true }
        if let id = tabs.newBookmarkFolder(in: windowState) { startRename(id, fresh: true) }
    }

    /// Tabs dragged from the sidebar into the bookmarks (with the rest of a multi-selection):
    /// into `parent` above `before`, or at the end of the bookmarks.
    private func landTabs(_ id: UUID, parent: Parent? = nil, before: UUID? = nil) {
        let group = tabs.selectedItems(in: windowState)
        let ids = group.contains(id) ? group : [id]
        tabs.moveToBookmarks(ids, in: windowState, parent: parent, before: before)
        if group.contains(id) { windowState.multiSelection.clear() }
    }

    /// A bookmark or a sidebar tab dropped on a row: into it when it is a folder, else just above it.
    private func drop(_ idString: String?, on index: Int, in lines: [Line]) -> Bool {
        dropTarget = nil
        guard let idString, let id = UUID(uuidString: idString), id != lines[index].id else { return false }
        let target = lines[index].item
        guard let source = lines.firstIndex(where: { $0.id == id }) else {
            // A tab from the sidebar.
            guard tabs.item(id) != nil, !tabs.isBookmark(id) else { return false }
            if target.isFolder {
                landTabs(id, parent: .folder(itemID: target.id))
                expanded.insert(target.id)
            } else {
                landTabs(id, parent: target.parent, before: target.id)
            }
            return true
        }
        if target.isFolder {
            guard !tabs.tree.subtree(of: id).contains(target.id) else { return false }
            tabs.move(id, to: .folder(itemID: target.id), after: nil)
            expanded.insert(target.id)
        } else {
            let flat = lines.map {
                TabsController.BookmarkLine(id: $0.id, isOpenFolder: $0.item.isFolder && expanded.contains($0.id))
            }
            tabs.moveBookmark(from: source, to: index, in: flat, window: windowState)
        }
        return true
    }

    private func activate(_ item: Item) {
        if item.isFolder {
            withAnimation(NookDesign.Motion.fold) {
                if expanded.contains(item.id) { expanded.remove(item.id) } else { expanded.insert(item.id) }
            }
        } else {
            tabs.openBookmark(item.id, in: windowState)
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

/// A section at the sidebar's foot (Shared with You, Bookmarks), as Arc's old divider: a rule,
/// then a header with the title, a count and a chevron that folds it, buttons that show on
/// hover, and the rows when open.
struct SidebarFootSection<Buttons: View, Content: View>: View {
    let title: String
    let count: Int
    let isOpen: Bool
    let toggle: () -> Void
    /// The header buttons as VoiceOver actions: hidden until hover, they are out of its reach.
    var actions: [(name: String, run: () -> Void)] = []
    @ViewBuilder var buttons: Buttons
    @ViewBuilder var content: Content

    @State private var isHovering = false

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(NookDesign.Surface.hairline)
                .frame(height: NookDesign.Size.hairlineWidth)
                .padding(.horizontal, NookDesign.Spacing.rowPadding)
            HStack(spacing: NookDesign.Spacing.xs) {
                // The title alone, the chevron at the right end (owner, 2026-12-15: no count
                // beside it); a click anywhere on the row but its buttons folds it.
                Button(action: toggle) {
                    HStack(spacing: 0) {
                        Text(title)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isOpen ? "Hide \(title)" : "Show \(title)")
                .accessibilityValue("\(count)")
                .accessibilityActions {
                    ForEach(actions.indices, id: \.self) { index in
                        Button(actions[index].name, action: actions[index].run)
                    }
                }
                buttons
                    .opacity(isHovering ? 1 : 0)
                Button(action: toggle) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHidden(true)
            }
            .font(NookDesign.Font.allo(13, weight: .medium))
            .padding(.leading, NookDesign.Spacing.rowPadding)
            .padding(.trailing, NookDesign.Spacing.xs)
            .frame(height: 32)
            if isOpen {
                content
            }
        }
        .padding(.top, NookDesign.Spacing.xs)
        .onHover { isHovering = $0 }
    }
}

/// A row the size and shape of a tab (a glyph where the favicon goes, the title, a chevron at
/// its right end) that opens its rows below it, as a folder does. Header buttons show on hover.
struct SidebarTabDropdown<Content: View>: View {
    let title: String
    let symbol: String
    let count: Int
    let isOpen: Bool
    let toggle: () -> Void
    /// In its right-click menu and as VoiceOver actions; nothing shows on hover.
    var actions: [(name: String, run: () -> Void)] = []
    /// The glyph while open; `symbol + ".fill"` when nil.
    var openSymbol: String? = nil
    /// A count in an accent circle before the chevron, as a notification (Shared with You).
    var badge: Int? = nil
    /// A plate even at rest, so the row stands out (Shared with You).
    var filled = false
    /// Takes tabs dragged from the sidebar onto the row, open or closed (Bookmarks).
    var dropZone: DropZoneID? = nil
    var onDrop: (UUID) -> Void = { _ in }
    @ViewBuilder var content: Content

    @State private var isHovering = false
    @ObservedObject private var dragSession = NookDragSessionManager.shared

    var body: some View {
        VStack(spacing: 0) {
            if let dropZone {
                NookDropZoneHostView(zoneID: dropZone, manager: dragSession, onDrop: onDrop) { header }
            } else {
                header
            }
            if isOpen {
                content
                    .transition(.opacity)
            }
        }
        // Opens and closes as folders do (`Motion.fold`), so the tabs below slide.
        .clipped()
    }

    private var isDropTarget: Bool {
        dropZone != nil && dragSession.isDragging && dragSession.activeZone == dropZone
    }

    private var header: some View {
            HStack(spacing: NookDesign.Spacing.md) {
                Image(systemName: isOpen ? (openSymbol ?? symbol + ".fill") : symbol)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: NookDesign.Size.favicon)
                Text(title)
                    .font(NookDesign.Tab.font)
                    .lineLimit(1)
                    .opacity(isHovering ? 1 : NookDesign.Tab.restingTitleOpacity)
                Spacer(minLength: 0)
                if let badge, badge > 0 {
                    Text(verbatim: "\(badge)")
                        .font(NookDesign.Font.allo(11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .frame(minWidth: 18, minHeight: 18)
                        .background(NookDesign.Surface.accent, in: Capsule())
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
                    .frame(width: 26, height: 26)
            }
            .padding(.leading, NookDesign.Spacing.rowPadding)
            .padding(.trailing, NookDesign.Spacing.xs)
            .frame(height: NookDesign.Tab.height)
            .contentShape(Rectangle())
            .nookTabSurface(selected: filled || isDropTarget, hovered: isHovering)
            .onHover { hovering in
                var instant = Transaction()
                instant.disablesAnimations = true
                withTransaction(instant) { isHovering = hovering }
            }
            .onTapGesture(perform: toggle)
            .contextMenu {
                ForEach(actions.indices, id: \.self) { index in
                    Button(actions[index].name, action: actions[index].run)
                }
            }
            .padding(.vertical, NookDesign.Tab.verticalInset)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(isOpen ? "Hide \(title)" : "Show \(title)")
            .accessibilityValue("\(count)")
            .accessibilityAction { toggle() }
            .accessibilityActions {
                ForEach(actions.indices, id: \.self) { index in
                    Button(actions[index].name, action: actions[index].run)
                }
            }
    }
}

/// A small glyph button in a foot section's header; lit in the accent when on.
struct SidebarHeaderButton: View {
    let symbol: String
    let label: String
    var lit = false
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(lit ? AnyShapeStyle(NookDesign.Surface.accent) : AnyShapeStyle(isHovering ? .primary : .secondary))
                .frame(width: 26, height: 26)
                .background(isHovering ? NookDesign.Surface.fill : .clear, in: NookDesign.Radius.shape(NookDesign.Radius.sm))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

/// An icon and a title for the sidebar's foot (New Tab), small and grey under the tabs
/// (owner, 2026-12-13: they were a tab's size and too big).
struct SidebarFootLabel<Trailing: View>: View {
    let title: String
    let systemImage: String
    @ViewBuilder var trailing: Trailing

    static var height: CGFloat { 30 }

    var body: some View {
        HStack(spacing: NookDesign.Spacing.sm) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 16, height: 16)
            Text(title)
                .font(NookDesign.Font.allo(13, weight: .medium))
                .lineLimit(1)
                .fixedSize()
            Spacer(minLength: 0)
            trailing
        }
        .foregroundStyle(.secondary)
    }
}

extension SidebarFootLabel where Trailing == EmptyView {
    init(title: String, systemImage: String) {
        self.init(title: title, systemImage: systemImage) { EmptyView() }
    }
}

/// New Tab in the sidebar's foot, the width of the sidebar.
struct NewTabRow: View {
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            SidebarFootLabel(title: "New Tab", systemImage: "plus")
                .padding(.horizontal, NookDesign.Spacing.rowPadding)
                .frame(height: SidebarFootLabel<EmptyView>.height)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .nookTabSurface(selected: false, hovered: isHovering)
        }
        .buttonStyle(.plain)
        .padding(.vertical, NookDesign.Tab.verticalInset)
        .onHover { hovering in
            withAnimation(NookDesign.Motion.hover(hovering)) { isHovering = hovering }
        }
        .help("New Tab (⌘T)")
    }
}
