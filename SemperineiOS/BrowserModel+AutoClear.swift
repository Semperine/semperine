// Licensed under GPL-3.0. See LICENSE.
//
//  BrowserModel+AutoClear.swift
//  NookiOS
//
//  Clear Data After, after DuckDuckGo's automatic clearing and Brave's Auto Shred: once the app
//  has been away for the time set in Settings, every site's cookies and storage go, as Clear
//  Website Data does, sparing the sites in favorites and pinned tabs. Tabs and history stay.
//  Off by default. The moment the app left is kept in UserDefaults, so a phone that ended the
//  app in the background still clears at the next launch.
//

import SwiftUI
import UIKit

extension BrowserModel {
    /// Settings, Data: minutes away before website data is cleared; 0 clears it on leaving,
    /// -1 never (the default).
    static let autoClearKey = "phone.autoClear.after"
    private static let autoClearLeftAtKey = "phone.autoClear.leftAt"

    static var autoClearMinutes: Int { UserDefaults.standard.object(forKey: autoClearKey) as? Int ?? -1 }

    func autoClearSceneChanged(to phase: ScenePhase) {
        let defaults = UserDefaults.standard
        let minutes = Self.autoClearMinutes
        guard minutes >= 0 else {
            defaults.removeObject(forKey: Self.autoClearLeftAtKey)
            return
        }
        switch phase {
        case .background:
            if defaults.object(forKey: Self.autoClearLeftAtKey) == nil {
                defaults.set(Date(), forKey: Self.autoClearLeftAtKey)
            }
            // On leaving: clear now, in the time iOS gives an app on its way out. If that runs
            // out, the stored moment clears it on return instead.
            guard minutes == 0 else { return }
            let task = UIApplication.shared.beginBackgroundTask(withName: "Clear website data")
            Task { @MainActor in
                await tabs.clearWebsiteData(keeping: tabs.keptHosts)
                defaults.removeObject(forKey: Self.autoClearLeftAtKey)
                if task != .invalid { UIApplication.shared.endBackgroundTask(task) }
            }
        case .active:
            guard let left = defaults.object(forKey: Self.autoClearLeftAtKey) as? Date else { return }
            defaults.removeObject(forKey: Self.autoClearLeftAtKey)
            guard Date().timeIntervalSince(left) >= TimeInterval(minutes * 60) else { return }
            Task { @MainActor in
                let count = await tabs.clearWebsiteData(keeping: tabs.keptHosts)
                if count > 0 { flash(count == 1 ? "1 site cleared." : "\(count) sites cleared.") }
            }
        default:
            break
        }
    }
}
