// Licensed under GPL-3.0. See LICENSE.
//
//  AppShortcuts.swift
//  NookiOS
//
//  What Semperine offers the rest of the phone: New Tab, New Private Tab and Open in
//  Semperine, for the Shortcuts app, Spotlight, Siri and the Action button. Each opens the
//  app and hands the model one plain request; nothing here reads or sends a page.
//

import AppIntents

struct NewTabIntent: AppIntent {
    static let title: LocalizedStringResource = "New Tab"
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        BrowserModel.shared?.startNewTab(private: false)
        return .result()
    }
}

struct NewPrivateTabIntent: AppIntent {
    static let title: LocalizedStringResource = "New Private Tab"
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        BrowserModel.shared?.startNewTab(private: true)
        return .result()
    }
}

/// An address or a search, opened in a new tab. For the Shortcuts app.
struct OpenInSemperineIntent: AppIntent {
    static let title: LocalizedStringResource = "Open in Semperine"
    static let openAppWhenRun = true

    @Parameter(title: "Address or Search")
    var text: String

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let model = BrowserModel.shared else { return .result() }
        model.sheet = nil
        if model.showsSwitcher { model.hideSwitcher() }
        if model.isPrivate { model.showRegular() }
        model.openInNewTab(text)
        return .result()
    }
}

struct SemperineShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: NewTabIntent(),
            phrases: ["New tab in \(.applicationName)", "Open a new \(.applicationName) tab"],
            shortTitle: "New Tab",
            systemImageName: "plus.square.on.square")
        AppShortcut(
            intent: NewPrivateTabIntent(),
            phrases: ["New private tab in \(.applicationName)", "Open a private \(.applicationName) tab"],
            shortTitle: "New Private Tab",
            systemImageName: "eye.slash")
    }
}
