// Licensed under GPL-3.0. See LICENSE.
//
//  SharedWithYouSection.swift
//  Semperine
//
//  Shared with You at the sidebar's foot (owner, 2026-12-15): a tab-shaped dropdown like
//  Bookmarks, filled in so it stands out, with the count in an accent circle like a
//  notification. It is an inbox for links from other apps, not a place to keep them ("It
//  shouldn't be links you want to keep there forever"): it shows only while it holds a link and
//  goes when the last one closes. Open, three rows show, then a scroll. Clear is in its
//  right-click menu.
//

import NookDesign
import NookTabsCore
import NookUI
import NookWeb
import SwiftUI

struct SharedWithYouSection: View {
    let spaceID: UUID

    @Environment(TabsController.self) private var tabs

    private static let visibleRows = 3

    var body: some View {
        if let folder = tabs.sharedFolder(in: spaceID) {
            let items = tabs.children(of: .folder(itemID: folder.id)).filter { !$0.isFolder }
            if !items.isEmpty {
                SidebarTabDropdown(title: "Shared with You", symbol: "shared.with.you", count: items.count,
                                   isOpen: tabs.isOpen(folder: folder.id),
                                   toggle: { withAnimation(NookDesign.Motion.fold) { tabs.toggleFolder(folder.id) } },
                                   actions: [("Clear Shared with You", { tabs.clearShared(in: spaceID) })],
                                   openSymbol: "shared.with.you", badge: items.count, filled: true) {
                    ScrollView(.vertical) {
                        VStack(spacing: 0) {
                            ForEach(items) { item in
                                SpaceTab(item: item)
                            }
                        }
                    }
                    .scrollIndicators(.never)
                    .frame(height: CGFloat(min(items.count, Self.visibleRows)) * NookDesign.Tab.stride)
                }
                // A line under it with room either side, so it is plain where the shared links
                // stop and the tabs start (owner, 2026-12-18: "I can't really even tell").
                Rectangle()
                    .fill(NookDesign.Surface.hairline)
                    .frame(height: NookDesign.Size.hairlineWidth)
                    .padding(.horizontal, NookDesign.Spacing.rowPadding)
                    .padding(.vertical, NookDesign.Spacing.md)
                    .accessibilityHidden(true)
            }
        }
    }
}
