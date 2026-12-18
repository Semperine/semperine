// Licensed under GPL-3.0. See LICENSE.
//
//  BrowserModel+Chrome.swift
//  NookiOS
//
//  Which sheet and which dialog the chrome is showing. The Mac routes these
//  through DialogManager and a settings window; the phone has one scene, so a
//  sheet and a dialog are each a single optional on the model.
//

import Foundation

/// The one sheet's two pages. Both open the same sheet; inside it, one button moves between them.
enum ChromeSheet: String, Identifiable {
    /// Tabs, favorites and the page's tools.
    case tabs
    case settings
    /// The open tabs as a list: the way to every tab on the phone.
    case list
    /// The pages visited, by day, from This Page's header.
    case history

    var id: String { rawValue }
}

enum ChromeDialog: Identifiable {
    case editPinnedURL(url: URL, title: String, onSave: (URL) -> Void)
    case createSpace(onCreate: (String, String) -> Void)
    case deleteSpace(name: String, tabCount: Int, isLast: Bool, onDelete: () -> Void)

    var id: String {
        switch self {
        case .editPinnedURL: "editPinnedURL"
        case .createSpace: "createSpace"
        case .deleteSpace: "deleteSpace"
        }
    }
}

extension BrowserModel {
    func present(_ sheet: ChromeSheet) {
        self.sheet = sheet
    }

    func present(_ dialog: ChromeDialog) {
        self.dialog = dialog
    }

    func dismissDialog() {
        dialog = nil
    }

    /// Hands-off checks cannot tap the tabs button, so a Debug launch argument opens the sheet
    /// for screenshotting: `-NookOpenSheet tabs` or `-NookOpenSheet settings`.
    func openDebugSheetIfRequested() {
        #if DEBUG
        guard let name = UserDefaults.standard.string(forKey: "NookOpenSheet"),
              let requested = ChromeSheet(rawValue: name) else { return }
        present(requested)
        #endif
    }
}
