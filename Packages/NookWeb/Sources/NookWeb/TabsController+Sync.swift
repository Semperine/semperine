// Licensed under GPL-3.0. See LICENSE.
//
//  TabsController+Sync.swift
//  Nook
//
//  Applies remote sync batches through the same apply(_:) path the tab
//  organizer uses, so selection moves, session teardown, compositor refresh
//  and saving all behave exactly as they do for any other tree change.
//

import Foundation
import NookSync
import NookTabsCore

extension TabsController: CloudSyncEngineDelegate {
    public var syncCurrentTree: TabTree { tree }

    public func syncApplyRemote(_ batch: RemoteBatch) {
        let (merged, changed) = SyncMerge.merge(batch, into: tree)
        guard changed else { return }
        apply(SyncMerge.change(from: tree, to: merged))
    }

    public func syncFetchDidComplete() {
        var next = tree
        // One list on every device: another device's space, just fetched, folds into the shared one.
        let folded = next.foldIntoOneSpace()
        let repaired = next.repair()
        guard folded || repaired else { return }
        if folded { log.notice("Sync: folded into one list, \(next.orderedSpaces.count) space(s) left") }
        let selections = regularWindows.map { ($0, $0.selectedItemID) }
        apply(SyncMerge.change(from: tree, to: next))
        guard let shared = tree.sharedSpaceID else { return }
        // A window on a space that is gone moves to the shared one, on the tab it was showing.
        for (window, selected) in selections where window.spaceID.flatMap({ tree.space($0) }) == nil {
            if let selected, tree.item(selected) != nil { window.selectedItemBySpace[shared] = selected }
            setSpace(shared, in: window)
        }
    }

    public func syncDisabledRemotely() {
        settings.syncEnabled = false
    }
}
