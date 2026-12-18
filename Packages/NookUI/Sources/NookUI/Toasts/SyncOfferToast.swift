// Licensed under GPL-3.0. See LICENSE.
//
//  SyncOfferToast.swift
//  Nook
//
//  One-time offer to turn on iCloud sync after an update, shown only while an
//  iCloud account is available and sync is off.
//

import SwiftUI
import NookDesign

public struct SyncOfferToast: View {
    let onTurnOn: () -> Void
    let onDismiss: () -> Void

    public init(onTurnOn: @escaping () -> Void, onDismiss: @escaping () -> Void) {
        self.onTurnOn = onTurnOn
        self.onDismiss = onDismiss
    }

    public var body: some View {
        ToastView(announcement: "Sync favorites and pinned tabs with iCloud?") {
            HStack(spacing: NookDesign.Spacing.md) {
                Image(systemName: "icloud")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)
                Text("Sync favorites and pinned tabs with iCloud?")
                    .font(NookDesign.Font.allo(14, weight: .medium))
                Button("Not Now", action: onDismiss)
                    .buttonStyle(SettingsPillButtonStyle())
                Button("Turn On", action: onTurnOn)
                    .buttonStyle(SettingsPillButtonStyle(prominent: true))
            }
        }
    }
}
