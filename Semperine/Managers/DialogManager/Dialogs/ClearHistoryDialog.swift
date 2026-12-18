// Licensed under GPL-3.0. See LICENSE.
//
//  ClearHistoryDialog.swift
//  Semperine
//
//  History, Clear History…: the app's own dialog, in place of the system's grey alert, so it
//  matches the other dialogs in light and dark (2026-12-13).
//

import SwiftUI
import NookDesign

struct ClearHistoryDialog: DialogPresentable {
    let onClear: () -> Void
    let onCancel: () -> Void

    func dialogHeader() -> DialogHeader {
        DialogHeader(
            icon: "clock.arrow.circlepath",
            title: "Clear your browsing history?",
            subtitle: "Every page in History is removed. This cannot be undone."
        )
    }

    @ViewBuilder
    func dialogContent() -> some View {
        EmptyView()
    }

    func dialogFooter() -> DialogFooter {
        DialogFooter(
            rightButtons: [
                DialogButton(
                    text: "Cancel",
                    variant: .secondary,
                    keyboardShortcut: .escape,
                    action: onCancel
                ),
                DialogButton(
                    text: "Clear History",
                    variant: .danger,
                    keyboardShortcut: .return,
                    action: onClear
                )
            ]
        )
    }
}
