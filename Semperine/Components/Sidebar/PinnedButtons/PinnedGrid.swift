// Licensed under GPL-3.0. See LICENSE.
//
//      PinnedGrid.swift
//      Nook
//
//      Created by Maciek Bagiński on 30/07/2025.
//
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import NookDesign
import NookTabsCore
import NookWeb
import NookUI

struct PinnedGrid: View {
    let width: CGFloat
    let spaceID: UUID?

    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(WindowRegistry.self) private var windowRegistry
    @ObservedObject private var dragSession = NookDragSessionManager.shared
    private let maxColumns = 4

    init(width: CGFloat, spaceID: UUID? = nil) {
        self.width = width
        self.spaceID = spaceID
    }

    private var tabs: TabsController { browserManager.tabs }

    /// Drops a multi-selection as a group when the dragged tab is part of it.
    private func dropOnFavorites(_ id: UUID, spaceID: UUID, index: Int) {
        let group = tabs.selectedItems(in: windowState)
        let land = { tabs.dropOnFavorites(id, spaceID: spaceID, index: index) }
        if group.contains(id) {
            tabs.dropGroup(group, dragged: id, drop: land)
            windowState.multiSelection.clear()
        } else {
            land()
        }
    }

    @ViewBuilder
    var body: some View {
        let effectiveSpaceID = spaceID ?? windowState.spaceID
        let items: [Item] = effectiveSpaceID.map { tabs.favorites(of: $0) } ?? []
        let colsCount: Int = columnCount(for: width, itemCount: items.count)

        if let spaceID = effectiveSpaceID {
            let zone = DropZoneID.favorites(spaceID: spaceID)
            // No favorites: nothing is drawn. The drop target appears only while a tab is dragged.
            if items.isEmpty, !dragSession.isDragging {
                EmptyView()
            } else if items.isEmpty {
                let isDragging = dragSession.isDragging

                NookDropZoneHostView(
                    zoneID: zone,
                    layout: .grid(count: 0, columns: colsCount),
                    manager: dragSession,
                    onDrop: { id, position in dropOnFavorites(id, spaceID: spaceID, index: position.index) }
                ) {
                    VStack(spacing: NookDesign.Spacing.md) {
                        Image(systemName: "star.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.secondary)

                        VStack(spacing: NookDesign.Spacing.xxs) {
                            Text("Drag to add Favorites")
                                .font(NookDesign.Font.label)
                                .foregroundStyle(.secondary)

                            Text("Favorites keep your most\nused sites and apps close")
                                .font(NookDesign.Font.secondary)
                                .foregroundStyle(.tertiary)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, NookDesign.Spacing.xl)
                    .padding(.horizontal, NookDesign.Spacing.lg)
                    .background {
                        NookDesign.Radius.shape(NookDesign.Radius.md)
                            .strokeBorder(style: StrokeStyle(lineWidth: NookDesign.Size.hairlineWidth, dash: [NookDesign.Spacing.sm, NookDesign.Spacing.xs]))
                            .foregroundStyle(isDragging ? NookDesign.Surface.dropBorderActive : NookDesign.Surface.dropBorderIdle)
                    }
                    .background {
                        NookDesign.Radius.shape(NookDesign.Radius.md)
                            .fill(isDragging ? NookDesign.Surface.fillPressed : Color.clear)
                    }
                    .animation(NookDesign.Motion.quick, value: isDragging)
                }
            } else {
                NookDropZoneHostView(
                    zoneID: zone,
                    layout: .grid(count: items.count, columns: colsCount),
                    manager: dragSession,
                    onDrop: { id, position in dropOnFavorites(id, spaceID: spaceID, index: position.index) }
                ) {
                    let preview = favoritePreview(in: zone, items: items)
                    let displayedIDs = preview?.itemIDs ?? items.map(\.id)
                    let previewColumns = columnCount(for: width, itemCount: displayedIDs.count)
                    LazyVGrid(columns: makeColumns(count: previewColumns), alignment: .center, spacing: NookDesign.Spacing.favoriteGap) {
                        ForEach(displayedIDs, id: \.self) { id in
                            if preview?.placeholderID == id {
                                essentialsPlaceholder
                            } else if let item = items.first(where: { $0.id == id }) {
                                PinnedTile(item: item, zone: zone, spaceID: spaceID)
                                    .opacity(dragSession.draggedItem?.tabId == id ? 0.0 : 1.0)
                            }
                        }
                    }
                }
                .contentShape(Rectangle())
                .fixedSize(horizontal: false, vertical: true)
                .allowsHitTesting(!browserManager.isSwitchingSpace)
            }
        }
    }

    /// Preview the committed order without mutating the favorites while dragging.
    private func favoritePreview(in zone: DropZoneID, items: [Item]) -> FavoriteDropPreview? {
        guard dragSession.isDragging, dragSession.activeZone == zone,
              let position = dragSession.dropPosition, position.zone == zone,
              let draggedID = dragSession.draggedItem?.tabId else { return nil }
        return FavoriteDropPreview(itemIDs: items.map(\.id), draggedID: draggedID,
                                   destinationBoundary: position.index)
    }

    private var essentialsPlaceholder: some View {
        NookDesign.Radius.shape(NookDesign.Radius.md)
            .fill(NookDesign.Surface.fillPressed)
            .frame(minWidth: NookDesign.Size.favoriteTile, minHeight: NookDesign.Size.favoriteTile)
    }

    private func columnCount(for width: CGFloat, itemCount: Int) -> Int {
        guard width > 0, itemCount > 0 else { return 1 }
        var cols = min(maxColumns, itemCount)
        while cols > 1 {
            let needed = CGFloat(cols) * NookDesign.Size.favoriteTile + CGFloat(cols - 1) * NookDesign.Spacing.favoriteGap
            if needed <= width { break }
            cols -= 1
        }
        return max(1, cols)
    }

    private func makeColumns(count: Int) -> [GridItem] {
        Array(
            repeating: GridItem(
                .flexible(minimum: NookDesign.Size.favoriteTile),
                spacing: NookDesign.Spacing.favoriteGap,
                alignment: .center
            ),
            count: count
        )
    }
}

private struct PinnedTile: View {
    let item: Item
    let zone: DropZoneID
    let spaceID: UUID

    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(WindowRegistry.self) private var windowRegistry
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.nookSettings) private var settings
    @ObservedObject private var dragSession = NookDragSessionManager.shared

    private var tabs: TabsController { browserManager.tabs }

    var body: some View {
        let session = tabs.session(for: item.id)
        let url = tabs.currentURL(for: item)?.absoluteString ?? ""
        NookDragSourceView(
            item: NookDragItem(tabId: item.id, title: tabs.title(for: item), urlString: url),
            icon: session?.favicon,
            zoneID: zone,
            manager: dragSession
        ) {
            PinnedTabView(
                tabName: tabs.title(for: item),
                tabURL: url,
                tabIcon: ItemFavicon(item: item, session: session),
                isActive: tabs.selectedItemID(in: windowState) == item.id,
                isUnloaded: session?.isUnloaded ?? true,
                hasLeftPinnedURL: tabs.hasLeftHome(item.id),
                onResetToPinnedURL: { tabs.resetToHome(item.id) },
                isDimmed: windowRegistry.activeWindowId != windowState.id,
                plate: NookDesign.Surface.selection(private: windowState.isIncognito),
                action: {
                    FavoritePreview.shared.dismiss()
                    tabs.select(item.id, in: windowState)
                }
            )
            .frame(maxWidth: .infinity)
            .anchorPreference(key: FavoritePreviewAnchorKey.self, value: .bounds) {
                FavoritePreview.shared.itemID == item.id && FavoritePreview.shared.windowID == windowState.id ? $0 : nil
            }
            .contextMenu {
                TabContextMenu(itemID: item.id, context: .favorite)
                    .environment(windowState)
                    .environment(tabs)
                    .environment(\.tabActions, browserManager)
            }
            .onHoverTracking { hovering in
                browserManager.hoveredPinnedTabId = hovering ? item.id : nil
                FavoritePreview.shared.tileHover(item, hovering: hovering, in: windowState, tabs: tabs)
            }
        }
    }
}
