// Licensed under GPL-3.0. See LICENSE.
//
//  Appearance.swift
//  Nook
//
//  Created by Maciek Bagiński on 07/12/2025.
//

import NookSettings
import SwiftUI

public struct SettingsAppearanceTab: View {
    @Environment(NookSettingsService.self) var nookSettings


    /// True when another screen's form hosts these sections, as the phone's one-page Settings does.
    private let embedded: Bool

    public init(embedded: Bool = false) { self.embedded = embedded }

    public var body: some View {
        @Bindable var settings = nookSettings
        SettingsFormShell(embedded: embedded) {
            // One card (owner, 2026-12-15: tidy Settings; Look and Layout held a row each). The
            // sidebar is always on the left and pages always have their border; the favorite
            // previews went with the Mac's favorites (owner, 2026-12-13: cut the extras).
            Section {
                SettingsMenuRow("Appearance", selection: $settings.appearanceMode) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                #if os(macOS)
                Toggle("Show link addresses on hover", isOn: $settings.showLinkStatusBar)
                #endif
            }
        }
        .settingsForm()
    }
}
