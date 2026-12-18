// Licensed under GPL-3.0. See LICENSE.
//
//  AdBlocker.swift
//  Nook
//
//  Created by Bain Gurley on 26/03/2026.
//

import SwiftUI

import NookBlocker
import NookDesign
import NookSettings

/// Blocking as a few switches in Privacy, not a page of filter lists (owner, 2026-12-12: "really
/// unnecessarily long, make it simpler and just part of a single menu"). The default lists are
/// always on with the blocker. Lists turned on by an older build stay on; only the ones these
/// switches name are added or removed.
public struct SettingsBlockingSection: View {
    @Environment(NookSettingsService.self) var nookSettings
    @Environment(\.contentBlocker) private var contentBlocker
    @State private var isUpdatingFilters = false

    /// Banners, newsletters, chat bubbles and share buttons; not cookie notices, which have
    /// their own switch, as on the phone.
    static let annoyanceLists = [
        "adguard-annoyances.txt", "ublock-annoyances-others.txt",
        "fanboy-annoyance.txt", "fanboy-social.txt",
    ]

    public init() {}

    public var body: some View {
        @Bindable var settings = nookSettings
        Section {
            Toggle("Block ads and trackers", isOn: $settings.adBlockerEnabled)
                .onChange(of: nookSettings.adBlockerEnabled) { _, enabled in
                    contentBlocker?.setEnabled(enabled)
                }
            Toggle("Hide cookie popups", isOn: listsBinding(NookSettingsService.cookieFilterLists))
                .disabled(!nookSettings.adBlockerEnabled)
            Toggle("Hide other annoyances", isOn: listsBinding(Self.annoyanceLists))
                .disabled(!nookSettings.adBlockerEnabled)
            LabeledContent {
                if isUpdatingFilters {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Button("Update Now") {
                        isUpdatingFilters = true
                        Task {
                            await contentBlocker?.recompileFilterLists()
                            isUpdatingFilters = false
                        }
                    }
                    .disabled(!nookSettings.adBlockerEnabled)
                }
            } label: {
                if let lastUpdate = nookSettings.adBlockerLastUpdate {
                    Text("Filters updated \(lastUpdate, style: .relative) ago")
                } else {
                    Text("Filters")
                }
            }
        } header: {
            Text("Blocking")
        } footer: {
            Text("Filters update by themselves every day. Turn blocking off for one site in that site's controls.")
                .settingsFooter()
        }
    }

    /// On when every list it names is on.
    private func listsBinding(_ filenames: [String]) -> Binding<Bool> {
        Binding(
            get: {
                nookSettings.adBlockerEnabled
                    && filenames.allSatisfy { nookSettings.enabledOptionalFilterLists.contains($0) }
            },
            set: { on in
                for filename in filenames {
                    if on {
                        if !nookSettings.enabledOptionalFilterLists.contains(filename) {
                            nookSettings.enabledOptionalFilterLists.append(filename)
                        }
                    } else {
                        nookSettings.enabledOptionalFilterLists.removeAll { $0 == filename }
                    }
                }
                contentBlocker?.filterListManager.enabledOptionalFilterListFilenames = Set(nookSettings.enabledOptionalFilterLists)
                Task { await contentBlocker?.recompileFilterLists() }
            }
        )
    }
}
