// Licensed under GPL-3.0. See LICENSE.
//
//  BookmarksPage.swift
//
//  The space's bookmarks, behind the bookmark button in the tab list's header: links and
//  folders that sync like favorites but are never tabs. A tap opens one in a new tab; a folder
//  opens in place. Swiping a row from its right edge removes it.
//

import NookUI
import SwiftUI
import NookDesign
import NookTabsCore
import NookWeb

struct BookmarksPage: View {
    let window: BrowserWindowState
    let onOpen: () -> Void

    @Environment(TabsController.self) private var tabs
    @EnvironmentObject private var model: BrowserModel
    @State private var expanded: Set<UUID> = []
    @State private var editMode: EditMode = .inactive
    @State private var renaming: UUID?
    @State private var renameText = ""

    private struct Line: Identifiable {
        let item: Item
        let depth: Int
        var id: UUID { item.id }
    }

    /// The bookmarks as one flat run of rows, folders followed by what is in them when open.
    private var lines: [Line] {
        guard let root = tabs.bookmarksParent(in: window) else { return [] }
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

    var body: some View {
        let lines = lines
        VStack(spacing: 0) {
            toolbar(hasLines: !lines.isEmpty)
            if lines.isEmpty {
                Text("No bookmarks yet.\nBookmark a page from This Page.")
                    .font(NookDesign.Font.bodyRegular)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, NookDesign.Spacing.xxl * 2)
                    .padding(.top, NookDesign.Spacing.xxxl * 2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else {
                List {
                    ForEach(lines) { line in
                        row(line)
                            .listRowInsets(EdgeInsets(top: 0, leading: NookDesign.Spacing.rowPadding, bottom: 0, trailing: NookDesign.Spacing.rowPadding))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .swipeActions(edge: .trailing, allowsFullSwipe: editMode == .inactive) {
                                Button {
                                    tabs.remove(line.item.id)
                                } label: {
                                    Label("Remove", systemImage: "xmark")
                                }
                                .tint(Color.gray)
                            }
                    }
                    // Edit's handles move a row; under an open folder puts it in that folder.
                    .onMove { from, to in
                        guard let source = from.first else { return }
                        let flat = lines.map {
                            TabsController.BookmarkLine(id: $0.id, isOpenFolder: $0.item.isFolder && expanded.contains($0.id))
                        }
                        tabs.moveBookmark(from: source, to: to, in: flat, window: window)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .environment(\.editMode, $editMode)
            }
        }
        .alert("Rename", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("New Folder", text: $renameText)
            Button("Cancel", role: .cancel) { renaming = nil }
            Button("Save") { commitRename() }
        }
    }

    /// New Folder, and Edit for moving rows by their handles.
    private func toolbar(hasLines: Bool) -> some View {
        HStack(spacing: NookDesign.Spacing.md) {
            Button {
                if let id = tabs.newBookmarkFolder(in: window) { startRename(id, fresh: true) }
            } label: {
                Text("New Folder")
                    .font(NookDesign.Font.caption)
                    .padding(.horizontal, NookDesign.Spacing.lg)
                    .frame(height: 34)
                    .background(NookDesign.Surface.raised, in: Capsule())
            }
            .buttonStyle(BouncyPress(scale: 0.95))
            Spacer(minLength: 0)
            if hasLines {
                Button {
                    var instant = Transaction(); instant.disablesAnimations = true
                    withTransaction(instant) { editMode = editMode == .active ? .inactive : .active }
                } label: {
                    Text(editMode == .active ? "Done" : "Edit")
                        .font(NookDesign.Font.caption)
                        .foregroundStyle(editMode == .active ? AnyShapeStyle(NookDesign.Surface.accent) : AnyShapeStyle(.primary))
                        .padding(.horizontal, NookDesign.Spacing.lg)
                        .frame(height: 34)
                        .background(NookDesign.Surface.raised, in: Capsule())
                }
                .buttonStyle(BouncyPress(scale: 0.95))
            }
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, NookDesign.Spacing.rowPadding)
        .padding(.bottom, NookDesign.Spacing.sm)
    }

    /// A new folder starts with an empty field, so what is typed is its name.
    private func startRename(_ id: UUID, fresh: Bool = false) {
        guard let item = tabs.item(id) else { return }
        renameText = fresh ? "" : title(item)
        renaming = id
    }

    private func commitRename() {
        guard let id = renaming else { return }
        renaming = nil
        let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        tabs.rename(id, name)
    }

    private func row(_ line: Line) -> some View {
        let item = line.item
        return Button {
            if item.isFolder {
                var instant = Transaction(); instant.disablesAnimations = true
                withTransaction(instant) {
                    if expanded.contains(item.id) { expanded.remove(item.id) } else { expanded.insert(item.id) }
                }
            } else {
                tabs.openBookmark(item.id, in: window)
                onOpen()
            }
        } label: {
            HStack(spacing: NookDesign.Spacing.lg) {
                Group {
                    if item.isFolder {
                        // A folder glyph, open while it is, as the Mac's list.
                        // In its colour when it has one (owner, 2026-12-17), filled so it shows.
                        let tint = FolderTint(item)
                        Glyph(expanded.contains(item.id) || tint != nil ? "folder.fill" : "folder", size: NookDesign.Size.rowGlyph)
                            .foregroundStyle(tint.map { AnyShapeStyle($0.color) } ?? AnyShapeStyle(.secondary))
                    } else if let url = item.url {
                        SiteIcon(url: url, fallback: "globe")
                    }
                }
                .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title(item))
                        .font(NookDesign.Font.title)
                        .lineLimit(1)
                    if let host = item.url?.host() {
                        Text(host.hasPrefix("www.") ? String(host.dropFirst(4)) : host)
                            .font(NookDesign.Font.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if item.isFolder {
                    Text("\(tabs.children(of: .folder(itemID: item.id)).count)")
                        .font(NookDesign.Font.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .padding(.leading, CGFloat(line.depth) * NookDesign.Spacing.xxl)
            .frame(height: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(BouncyPress(scale: 0.97))
        .contextMenu {
            if !item.isFolder, let url = item.url {
                Button("Copy Link", systemImage: "link") {
                    UIPasteboard.general.setURL(model.blocker.cleanedForSharing(url), localOnly: false)
                    model.flash("Link copied.")
                }
            }
            Button("Rename", systemImage: "pencil") { startRename(item.id) }
            if item.isFolder {
                FolderTintMenu(current: FolderTint(item)) { tabs.setTint(item.id, $0?.rawValue) }
                Button("New Folder Inside", systemImage: "folder.badge.plus") {
                    if let id = tabs.newBookmarkFolder(in: window, parent: .folder(itemID: item.id)) {
                        expanded.insert(item.id)
                        startRename(id, fresh: true)
                    }
                }
                Button("Ungroup", systemImage: "folder.badge.minus") { tabs.ungroupBookmarkFolder(item.id) }
            }
            Button("Remove", systemImage: "xmark", role: .destructive) { tabs.remove(item.id) }
        }
        .accessibilityHint(item.isFolder ? "Folder" : "Opens in a new tab")
    }

    private func title(_ item: Item) -> String {
        let title = item.displayTitle
        if !title.isEmpty { return title }
        return item.url?.host() ?? (item.isFolder ? "Folder" : "Bookmark")
    }
}
