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
    @State private var draftName: String = ""
    @FocusState private var nameFieldFocused: Bool

    @Environment(BrowserWindowState.self) private var windowState
    private let renameState = SidebarRenameState.shared

    @Environment(TabsController.self) private var tabs
    private var isOpen: Bool { tabs.isOpen(folder: item.id) }
    private var isRenaming: Bool { renameState.itemID == item.id }

    public init(
        item: Item,
        spaceID: UUID,
        isDropTarget: Bool = false
    ) {
        self.item = item
        self.spaceID = spaceID
        self.isDropTarget = isDropTarget
    }

    /// Opening or closing a folder. On the phone, snappy with a touch of bounce, like the
    /// rest of its chrome; the Mac keeps its own.
    #if os(iOS)
    private static let fold = Animation.spring(response: 0.26, dampingFraction: 0.92)
    #else
    private static let fold = NookDesign.Motion.spring
    #endif

    private var flushOnPhone: Bool {
        #if os(iOS)
        return true
        #else
        return false
        #endif
    }

    public var body: some View {
        Button(action: {
            withAnimation(Self.fold) {
                tabs.toggleFolder(item.id)
            }
        }) {
            HStack(spacing: NookDesign.Spacing.md) {
                Image(systemName: "chevron.right")
                    .font(.system(size: NookDesign.Size.rowGlyph - 1, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    // The chevron takes a favicon's place, so folder names line up with tab titles.
                    .frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
                    .animation(NookDesign.Motion.standard, value: isOpen)

                // A live folder keeps its source's symbol; an ordinary one needs no icon.
                if let liveSymbol {
                    Image(systemName: liveSymbol)
                        .font(.system(size: NookDesign.Size.spaceIcon, weight: .medium))
                        .foregroundStyle(.secondary)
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

                if !isHovering {
                    Text("\(tabs.children(of: .folder(itemID: item.id)).count)")
                        .font(NookDesign.Font.caption)
                        .foregroundStyle(.tertiary)
                }

                if isHovering && !isRenaming {
                    Menu {
                        folderMenu
                    } label: {
                        Image(systemName: "ellipsis.circle.fill")
                    }
                    .buttonStyle(NookIconButtonStyle(size: NookDesign.Size.rowButton, radius: NookDesign.Radius.sm))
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
            withAnimation(NookDesign.Motion.hover(hovering)) {
                isHovering = hovering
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
