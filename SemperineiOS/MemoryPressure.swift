// Licensed under GPL-3.0. See LICENSE.
//
//  MemoryPressure.swift
//  NookiOS
//
//  Jetsam does not warn twice. The process's own pressure source fires first: at its
//  early warning the pages no window shows are unloaded, all but the two tabs used last,
//  so going back to the tab just left does not reload it. At critical pressure, and at
//  UIKit's memory warning, every hidden page is unloaded. Both are callbacks, not a poll.
//

import Foundation
import UIKit
import OSLog
import NookWeb

@MainActor
final class MemoryPressureWatcher {
    private let logger = Logger(subsystem: "com.gstudios.nook", category: "Memory")
    private let source: DispatchSourceMemoryPressure
    private var observer: NSObjectProtocol?
    private weak var tabs: TabsController?
    /// The tabs used last, most recent first, that an early warning leaves loaded.
    private let recent: @MainActor () -> [UUID]

    init(tabs: TabsController, recent: @escaping @MainActor () -> [UUID] = { [] }) {
        self.tabs = tabs
        self.recent = recent
        source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                let critical = self.source.data.contains(.critical)
                self.unload(critical ? "critical" : "pressure", keepsRecent: !critical)
            }
        }
        source.resume()

        observer = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.unload("warning") }
        }
    }

    deinit {
        source.cancel()
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    private func unload(_ reason: String, keepsRecent: Bool = false) {
        let before = tabs?.sessions.filter { !$0.isUnloaded }.count ?? 0
        tabs?.unloadAllHidden(keeping: keepsRecent ? Set(recent().prefix(2)) : [])
        let after = tabs?.sessions.filter { !$0.isUnloaded }.count ?? 0
        logger.notice("memory \(reason, privacy: .public): loaded pages \(before) -> \(after)")
    }

    #if DEBUG
    /// Neither signal can be raised from outside the process, so
    /// `-NookSimulateMemoryWarning 1` posts the warning to check the unload path.
    /// The DispatchSource half still needs Simulator > Debug > Simulate Memory
    /// Warning, or real pressure on a device.
    static func simulateWarningIfRequested() {
        guard UserDefaults.standard.bool(forKey: "NookSimulateMemoryWarning") else { return }
        NotificationCenter.default.post(
            name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
    }
    #endif
}
