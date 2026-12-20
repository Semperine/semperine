// Licensed under GPL-3.0. See LICENSE.
//
//  TabFolderView.swift
//  Nook
//
//  Created by Jonathan Caudill on 2025-09-24.
//

import NookTabsCore
import SwiftUI
import NookDesign
import NookWeb

/// A folder header row in the sidebar outline. Its children are separate rows below it.
public struct TabFolderView: View {
    let item: Item
    let spaceID: UUID
    /// True while a drag would drop into this folder.
    var isDropTarget: Bool = false

    @State private var isHovering: Bool = false
    @State private var isMenuHovering: Bool = false
    @State private var draftName: String = ""
    @FocusState private var nameFieldFocused: Bool

    @Environment(BrowserWindowState.self) private var windowState
    private let renameState = SidebarRenameState.shared

    @Environment(TabsController.self) private var tabs
    private var isOpen: Bool { tabs.isOpen(folder: item.id) }
    private var isRenaming: Bool { renameState.itemID == item.id }

    /// Where the menu button can be found: always on the Mac, with the row's hover elsewhere.
    private var menuZoneActive: Bool {
        #if os(macOS)
        !isRenaming
        #else
        isHovering && !isRenaming
        #endif
    }
    /// On its spot only, on the Mac and with an iPad's pointer alike.
    private var showsMenu: Bool { isMenuHovering }

    public init(
        item: Item,
        spaceID: UUID,
        isDropTarget: Bool = false
    ) {
        self.item = item
        self.spaceID = spaceID
        self.isDropTarget = isDropTarget
    }


    private var flushOnPhone: Bool {
        #if os(iOS)
        return true
        #else
        return false
        #endif
    }

    public var body: some View {
        Button(action: {
            // Quick but smooth, on both apps (`Motion.fold`).
            withAnimation(NookDesign.Motion.fold) { tabs.toggleFolder(item.id) }
        }) {
            HStack(spacing: NookDesign.Spacing.md) {
                Image(systemName: "chevron.right")
                    .font(.system(size: NookDesign.Size.rowGlyph - 1, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    // The chevron takes a favicon's place, so folder names line up with tab titles.
                    .frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))

                // A live folder keeps its source's symbol; an ordinary one needs no icon.
                if let liveSymbol {
                    Image(systemName: liveSymbol)
                        .font(.system(size: NookDesign.Size.spaceIcon, weight: .medium))
                        .foregroundStyle(.secondary)
                } else if let tint = FolderTint(item) {
                    // A bookmark folder in its colour (`Item.tint`), as the Mac's sidebar shows
                    // the bookmarks now.
                    Image(systemName: "folder.fill")
                        .font(.system(size: NookDesign.Size.spaceIcon, weight: .medium))
                        .foregroundStyle(tint.color)
                }

                if isRenaming {
                    TextField("", text: $draftName)
                        .accessibilityLabel("Folder Name")
                        .font(NookDesign.Tab.font)
                        .foregroundStyle(.primary)
                        .textFieldStyle(PlainTextFieldStyle())
                        .autocorrectionDisabled()
                        .focused($nameFieldFocused)
                        .onAppear {
                            draftName = item.displayTitle
                            DispatchQueue.main.async { nameFieldFocused = true }
                        }
                        .onSubmit { commitRename() }
                        .onEscapeKey { cancelRename() }
                } else {
                    Text(item.displayTitle)
                        .font(NookDesign.Tab.font)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer(minLength: NookDesign.Spacing.xs)

                // The count rests where the menu button is; the button shows only while the
                // pointer is on that spot, not anywhere on the row, as a tab's close button
                // (owner, 2026-12-14). On the phone (an iPad pointer) it comes with the row's hover.
                ZStack(alignment: .trailing) {
                    Text("\(tabs.children(of: .folder(itemID: item.id)).count)")
                        .font(NookDesign.Font.caption)
                        .foregroundStyle(.tertiary)
                        .opacity(showsMenu ? 0 : 1)

                    if menuZoneActive {
                        Menu {
                            folderMenu
                        } label: {
                            Image(systemName: "ellipsis")
                        }
                        // The row's full height at its right end, as a tab's close button.
                        .buttonStyle(NookIconButtonStyle(size: NookDesign.Tab.height, radius: NookDesign.Tab.radius))
                        .opacity(showsMenu ? 1 : 0)
                        .contentShape(Rectangle())
                        .padding(.trailing, -NookDesign.Spacing.rowPadding)
                        .onHoverTracking { hovering in
                            var instant = Transaction()
                            instant.disablesAnimations = true
                            withTransaction(instant) { isMenuHovering = hovering }
                        }
                    }
                }
            }
            // On the phone the folder sits flush with the list's edge, as an unselected tab
            // does (`SpaceTab.leadingInset`), unless a drop lights its plate.
            .padding(.leading, flushOnPhone && !isDropTarget ? 0 : NookDesign.Spacing.rowPadding)
            .padding(.trailing, NookDesign.Spacing.rowPadding)
            .frame(height: NookDesign.Tab.height)
            .frame(maxWidth: .infinity)
            .nookTabSurface(selected: isDropTarget, hovered: isHovering)
        }
        .buttonStyle(NookTabButtonStyle())
        .padding(.vertical, NookDesign.Tab.verticalInset)
        .onHoverTracking { hovering in
            // Instant both ways (owner, 2026-12-14).
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) {
                isHovering = hovering
                if !hovering { isMenuHovering = false }
            }
        }
        .contextMenu {
            folderMenu
                .environment(windowState)
                .environment(tabs)
        }
        .onChange(of: nameFieldFocused) { _, focused in
            if isRenaming && !focused { commitRename() }
        }
    }

    private var folderMenu: some View {
        FolderContextMenu(itemID: item.id, onRename: startRenaming)
    }

    // MARK: - Live

    private var liveSymbol: String? {
        switch item.live {
        case nil: return nil
        case .githubIssues?: return "smallcircle.filled.circle"
        case .githubNotifications?: return "bell"
        case .asanaTasks?: return "checkmark.circle"
        case let source?: return source.feedURL != nil ? "dot.radiowaves.up.forward" : "arrow.triangle.pull"
        }
    }

    // MARK: - Rename

    private func startRenaming() {
        draftName = item.displayTitle
        renameState.itemID = item.id
    }

    private func cancelRename() {
        renameState.itemID = nil
        nameFieldFocused = false
    }

    private func commitRename() {
        guard isRenaming else { return }
        let newName = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !newName.isEmpty && newName != item.displayTitle {
            tabs.rename(item.id, newName)
        }
        cancelRename()
    }
}
