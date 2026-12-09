// Licensed under GPL-3.0. See LICENSE.
//
//  NookiOSApp.swift
//  NookiOS
//

import SwiftUI
import NookUI

@main
struct NookiOSApp: App {
    @StateObject private var model = BrowserModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .nookEnvironment(model)
        }
        // iOS may end the app any time after it leaves the screen, so tabs are written and
        // pending sync changes are sent on the way out.
        .onChange(of: scenePhase) { _, phase in
            model.sceneChanged(to: phase)
            model.autoClearSceneChanged(to: phase)
            guard phase == .background else { return }
            model.tabs.save()
            model.tabs.syncEngine?.flushForTermination()
        }
    }
}

extension View {
    /// Everything the shared rows, menus and settings bodies read. Sheets do not
    /// inherit these, so the sheet contents apply the same modifier.
    func nookEnvironment(_ model: BrowserModel) -> some View {
        self
            .environmentObject(model)
            .environment(model.tabs)
            .environment(model.window)
            .environment(model.windowRegistry)
            .environment(model.settings)
            .environment(\.nookSettings, model.settings)
            .environment(\.tabActions, model)
            .environment(\.contentBlocker, model.blocker)
    }
}
