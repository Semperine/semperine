// Licensed under GPL-3.0. See LICENSE.
//
//  DialogView.swift
//  Nook
//
//  Created by Maciek Bagiński on 04/08/2025.
//

import SwiftUI
import NookDesign

struct DialogView: View {
    @EnvironmentObject var browserManager: BrowserManager

    var body: some View {
        ZStack {
            if browserManager.dialogManager.isVisible,
               let dialog = browserManager.dialogManager.activeDialog {
                overlayBackground
                dialogContent(dialog)
                    // VoiceOver stays in the dialog, not on the page behind it.
                    .accessibilityAddTraits(.isModal)
                    .zIndex(1)
            }
        }
        // Dialogs come and go at once (owner, 2026-12-14).
        .transaction { $0.animation = nil }
        .onChange(of: browserManager.dialogManager.isVisible) { _, isVisible in
            if isVisible {
                // Resign WebView first responder so keyboard events reach the dialog
                if let window = NSApp.keyWindow {
                    window.makeFirstResponder(nil)
                }
            }
        }
    }

    @ViewBuilder
    private var overlayBackground: some View {
        NookDesign.Surface.scrim
            .ignoresSafeArea()
            .onTapGesture {
                browserManager.dialogManager.closeDialog()
            }
    }

    @ViewBuilder
    private func dialogContent(_ dialog: AnyView) -> some View {
        HStack {
            Spacer()
            dialog
            Spacer()
        }
    }
}
