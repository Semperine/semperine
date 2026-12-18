// Licensed under GPL-3.0. See LICENSE.
//
//  TabTree+OneList.swift
//  NookTabsCore
//
//  Semperine shows one list of tabs. Each device makes its own space on first launch, so the
//  first sync leaves two: one per device, and each device would go on showing only its own.
//  Folding moves everything into one space and deletes the rest, so every device shows the
//  same favorites and pinned tabs.
//

import Foundation

extension TabTree {
    /// The space every device keeps: the one holding the most favorites and pinned items, so a
    /// device with a real list never loses to a fresh one. Ties go to display order. Every device
    /// sees the same synced items after a fetch, so every device picks the same space.
    public var sharedSpaceID: UUID? {
        let live = orderedSpaces.filter { !$0.isAgent }
        let groups = childrenByParent()
        func synced(_ space: SpaceRecord) -> Int {
            (groups[.favorites(spaceID: space.id)]?.count ?? 0) + (groups[.pinned(spaceID: space.id)]?.count ?? 0)
        }
        var keep = live.first
        for space in live.dropFirst() {
            if let current = keep, synced(space) > synced(current) { keep = space }
        }
        return keep?.id
    }

    /// Moves every other space's favorites, pinned items and tabs to the end of the shared
    /// space's sections and deletes those spaces. A favorite the shared space already has (same
    /// URL) is dropped instead of doubled. Returns true when anything changed.
    ///
    /// Items still sitting in a deleted space are moved too: another device may fold first and
    /// delete this device's space before its tabs have left it. And if two devices fold at once
    /// and each deletes the other's space, the next fold brings one back, so there is always a
    /// list to show.
    ///
    /// ponytail: the kept space's website data store is the one that survives. A device whose own
    /// space lost starts signed out in the shared one; its old store stays on disk, unused.
    @discardableResult
    public mutating func foldIntoOneSpace(now: Date = Date()) -> Bool {
        var changed = false
        let groups = childrenByParent()
        var holding: [UUID: Int] = [:]
        for (parent, children) in groups {
            if let spaceID = parent.spaceID { holding[spaceID, default: 0] += children.count }
        }

        if !spaces.values.contains(where: { $0.deletedAt == nil && !$0.isAgent }) {
            // Every space is deleted. Bring back the one still holding the most, ties by order.
            let dead = spaces.values.filter { !$0.isAgent }.sorted(by: Self.sortKey)
            guard var revived = dead.first else { return false }
            for space in dead.dropFirst() where holding[space.id, default: 0] > holding[revived.id, default: 0] {
                revived = space
            }
            spaces[revived.id]?.deletedAt = nil
            spaces[revived.id]?.modifiedAt = now
            changed = true
        }

        guard let keep = sharedSpaceID else { return changed }
        let live = orderedSpaces.filter { !$0.isAgent }.map(\.id)
        let agents = Set(spaces.values.filter(\.isAgent).map(\.id))
        let others = Set(live).union(holding.keys).subtracting([keep]).subtracting(agents)

        for spaceID in others.sorted(by: { $0.uuidString < $1.uuidString }) {
            let sections: [(from: Parent, to: Parent)] = [
                (.favorites(spaceID: spaceID), .favorites(spaceID: keep)),
                (.pinned(spaceID: spaceID), .pinned(spaceID: keep)),
                (.tabs(spaceID: spaceID), .tabs(spaceID: keep)),
                (.bookmarks(spaceID: spaceID), .bookmarks(spaceID: keep)),
            ]
            for (from, to) in sections {
                var known = Set<URL>()
                var isFavorites = false
                if case .favorites = to {
                    isFavorites = true
                    known = Set(children(of: to).compactMap(\.url))
                }
                var last = children(of: to).last?.order
                for item in children(of: from) {
                    if isFavorites, let url = item.url, !known.insert(url).inserted {
                        items[item.id]?.deletedAt = now
                        items[item.id]?.modifiedAt = now
                        changed = true
                        continue
                    }
                    let order = OrderKey.between(last, nil) ?? item.order
                    items[item.id]?.parent = to
                    items[item.id]?.order = order
                    items[item.id]?.modifiedAt = now
                    last = order
                    changed = true
                }
            }
            if spaces[spaceID]?.deletedAt == nil, spaces[spaceID] != nil {
                spaces[spaceID]?.deletedAt = now
                spaces[spaceID]?.modifiedAt = now
                changed = true
            }
        }
        return changed
    }
}
