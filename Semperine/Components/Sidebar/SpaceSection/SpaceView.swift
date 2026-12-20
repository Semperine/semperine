// Licensed under GPL-3.0. See LICENSE.
//
//  SpaceView.swift
//  Nook
//
//  Created by Maciek Bagiński on 04/08/2025.
//
//  A space's sidebar outline: pinned section rows, the separator and new-tab button, then
//  tabs section rows. Rows come flattened from `TabsController.rows(space:)`; each section is
//  one drop zone whose rows all share `Tab.stride` height (including vertical card insets), which the
//  drop position math in `NookDragSessionManager` relies on.
//

import SwiftUI
import NookDesign
import NookTabsCore
import NookWeb
import NookUI

struct SpaceView: View {
    let spaceID: UUID
    let isActive: Bool
    @Binding var isSidebarHovered: Bool

    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.nookSettings) private var nookSettings
    @ObservedObject private var dragSession = NookDragSessionManager.shared
    @State private var isUserScrolling = false
    @State private var showsScrollIndicator = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(spaceID: UUID, isActive: Bool, isSidebarHovered: Binding<Bool>) {
        self.spaceID = spaceID
        self.isActive = isActive
        self._isSidebarHovered = isSidebarHovered
    }

    private var tabs: TabsController { browserManager.tabs }

    private var outerWidth: CGFloat {
        let visibleWidth = windowState.sidebarWidth
        if visibleWidth > 0 {
            return visibleWidth
        }
        return max(browserManager.getSavedSidebarWidth(for: windowState), 0)
    }

    private var innerWidth: CGFloat {
        max(outerWidth - NookDesign.Spacing.sidebarInset * 2, 0)
    }

    var body: some View {
        let rows = tabs.rows(space: spaceID)
        // Shared with You keeps to the sidebar's foot (`SharedWithYouSection`), out of this list.
        let shared = tabs.sharedFolder(in: spaceID)?.id
        let regular = rows.filter { row in
            row.section == .tabs && row.item.id != shared && !(shared.map { row.item.parent == .folder(itemID: $0) } ?? false)
        }
        // Pinned tabs fold into the bookmarks at launch; one pinned on the phone shows here
        // until then.
        let pinned = rows.filter { $0.section == .pinned }

        ScrollView(.vertical) {
            // Above the line, the pinned tabs and folders, synced to every device; below it,
            // this Mac's own tabs, which never sync (owner, 2026-12-15: "the top part of tabs
            // are synced like before, and the bottom one below the line are per device"). An
            // empty top shows a drop slot only while a tab is dragged. No Clear on the line:
            // the sidebar's menu has Close Other Tabs.
            //
            // Bookmarks are behind the top row's button, not here (owner, 2026-12-19: "the
            // bookmarks on desktop are still not in the small icon"); a tab on a bookmarked page
            // carries a blue mark instead. Then Shared with You while it holds links, with a line
            // under it, then this Mac's tabs.
            VStack(spacing: NookDesign.Spacing.sectionGap) {
                if !pinned.isEmpty {
                    sectionList(.pinned(spaceID: spaceID), rows: pinned, showsTail: false)
                    sectionRule
                }
                if !windowState.isIncognito {
                    SharedWithYouSection(spaceID: spaceID)
                }
                sectionList(.tabs(spaceID: spaceID), rows: regular, showsTail: true)
            }
            .frame(minWidth: 0, maxWidth: innerWidth, alignment: .leading)
            // Inset the rows, not the scroll viewport: the indicator belongs at the sidebar edge.
            .padding(.horizontal, NookDesign.Spacing.sidebarInset)
        }
        .contentMargins(.trailing, 0, for: .scrollIndicators)
        .scrollIndicators(showsScrollIndicator && !windowState.isSidebarResizeHovered ? .visible : .hidden)
        .onScrollPhaseChange { _, phase in
            // Tracking alone (a finger resting on the pad) is not scrolling.
            isUserScrolling = phase == .interacting || phase == .decelerating
            if isUserScrolling { showsScrollIndicator = true }
        }
        .task(id: isUserScrolling) {
            guard !isUserScrolling else { return }
            do {
                try await Task.sleep(for: .milliseconds(650))
                showsScrollIndicator = false
            } catch {
                // A new scroll cancels the pending hide.
            }
        }
        .onDisappear {
            isUserScrolling = false
            showsScrollIndicator = false
        }
        .contentShape(Rectangle())
        .frame(minWidth: 0, maxWidth: outerWidth, alignment: .leading)
    }

    // MARK: - Sections

    private var sectionRule: some View {
        Rectangle()
            .fill(NookDesign.Surface.hairline)
            .frame(height: NookDesign.Size.hairlineWidth)
            .padding(.horizontal, NookDesign.Spacing.rowPadding)
            .padding(.vertical, NookDesign.Spacing.xs)
            .accessibilityHidden(true)
    }

    private func sectionList(_ section: Parent, rows: [Row], showsTail: Bool) -> some View {
        let zone = DropZoneID.section(section)
        let position = dragSession.dropPosition?.zone == zone ? dragSession.dropPosition : nil
        let isSource = dragSession.isDragging && dragSession.sourceZone == zone
        let isDestination = position != nil || (isSource && dragSession.dropPosition == nil && dragSession.activeZone == zone)
        let boundary = position.map { $0.index + ($0.placement == .after ? 1 : 0) }
        let preview = TabReorderPreview(
            rows: rows, draggedID: dragSession.draggedItem?.tabId ?? spaceID,
            destinationBoundary: boundary, sourceInThisSection: isSource,
            isDestination: isDestination, isIntoFolder: position?.placement == .into
        )
        return NookDropZoneHostView(
            zoneID: zone,
            layout: .rows(rows),
            manager: dragSession,
            onDrop: { itemID, position in
                let group = tabs.selectedItems(in: windowState)
                let land = { tabs.drop(itemID, at: position, section: section, rows: rows) }
                if group.contains(itemID) {
                    tabs.dropGroup(group, dragged: itemID, drop: land)
                    windowState.multiSelection.clear()
                } else {
                    land()
                }
            }
        ) {
            VStack(spacing: 0) {
                let content = Group {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        rowView(row, zone: zone, isDropTarget: position == DropPosition(zone: zone, index: index, placement: .into))
                            .padding(.leading, CGFloat(row.depth) * NookDesign.Spacing.folderIndent)
                            // Zen keeps a dimmed source in place while its floating card
                            // follows the pointer freely; only the insertion marker moves.
                            .opacity(preview.containsDraggedRow(id: row.id) ? (dragSession.isFinishingDrag ? 0 : 0.3) : 1)
                            // Only release makes the neighboring rows move aside, in sync
                            // with the native floating card's 100ms landing animation.
                            .offset(y: dragSession.isFinishingDrag ? CGFloat(preview.rowOffset(for: row.id)) * NookDesign.Tab.stride : 0)
                            .animation(reduceMotion ? nil : NookDesign.Motion.tabReorder, value: dragSession.isFinishingDrag)
                    }
                }
                if dragSession.isDragging {
                    VStack(spacing: 0) { content }
                } else {
                    // A closed tab leaves at once and the rest close up at once (owner,
                    // 2026-12-14: no waiting to see things); they faded and slid for 0.2 s.
                    LazyVStack(spacing: 0) { content }
                }
                if dragSession.isFinishingDrag, !isSource, isDestination, preview.gapIndex != nil, !rows.isEmpty {
                    Color.clear.frame(height: NookDesign.Tab.stride)
                }

                if rows.isEmpty, !showsTail, dragSession.isDragging {
                    emptySectionSlot(isActive: dragSession.activeZone == zone)
                }

                if showsTail {
                    Color.clear
                        .contentShape(Rectangle())
                        .conditionalWindowDrag()
                        .frame(minHeight: NookDesign.Size.dropTail, maxHeight: .infinity)
                }
            }
            .frame(minWidth: 0, maxWidth: innerWidth, alignment: .leading)
            .overlay(alignment: .topLeading) {
                if !dragSession.isFinishingDrag, let gap = boundary, preview.gapIndex != nil {
                    dropLine
                        .padding(.leading, dropLineIndent)
                        .offset(y: CGFloat(gap) * NookDesign.Tab.stride)
                        .animation(reduceMotion ? nil : NookDesign.Motion.tabReorder, value: gap)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
        }
    }

    private func emptySectionSlot(isActive: Bool) -> some View {
        NookDesign.Radius.shape(NookDesign.Radius.md)
            .strokeBorder(style: StrokeStyle(lineWidth: NookDesign.Size.hairlineWidth, dash: [NookDesign.Spacing.sm, NookDesign.Spacing.xs]))
            .foregroundStyle(isActive ? NookDesign.Surface.dropBorderActive : NookDesign.Surface.dropBorderIdle)
            .background(NookDesign.Radius.shape(NookDesign.Radius.md).fill(isActive ? NookDesign.Surface.fillPressed : Color.clear))
            .frame(height: NookDesign.Tab.height)
            .padding(.vertical, NookDesign.Tab.verticalInset)
            .animation(NookDesign.Motion.quick, value: isActive)
    }

    /// Leading inset of a drop line. The overlay spans the row including its depth padding.
    private var dropLineIndent: CGFloat {
        CGFloat(dragSession.dropDepth) * NookDesign.Spacing.folderIndent
    }

    private var dropLine: some View {
        HStack(spacing: 0) {
            Circle()
                .strokeBorder(Color.primary.opacity(0.7), lineWidth: NookDesign.Tab.dropIndicatorHeight)
                .frame(width: NookDesign.Tab.dropIndicatorDot, height: NookDesign.Tab.dropIndicatorDot)
            Capsule()
                .fill(Color.primary.opacity(0.7))
                .frame(height: NookDesign.Tab.dropIndicatorHeight)
        }
        .frame(height: NookDesign.Tab.dropIndicatorDot)
        .offset(y: -NookDesign.Tab.dropIndicatorDot / 2)
    }

    private func rowView(_ row: Row, zone: DropZoneID, isDropTarget: Bool) -> some View {
        let session = tabs.session(for: row.item.id)
        let group = windowState.multiSelection.contains(row.id) ? tabs.selectedItems(in: windowState) : []
        return NookDragSourceView(
            item: NookDragItem(tabId: row.item.id, title: tabs.title(for: row.item), urlString: tabs.currentURL(for: row.item)?.absoluteString ?? "",
                                count: group.contains(row.id) ? group.count : nil),
            icon: row.item.isFolder ? Image(systemName: "folder.fill") : session?.favicon,
            zoneID: zone,
            manager: dragSession
        ) {
            if row.item.isFolder {
                TabFolderView(item: row.item, spaceID: spaceID, isDropTarget: isDropTarget)
            } else {
                SpaceTab(item: row.item, hasChildren: row.hasChildren)
            }
        }
        .id(row.item.id)
    }
}
