// Licensed under GPL-3.0. See LICENSE.
//
//  Extensions.swift
//  Nook
//
//  Created by Maciek Bagiński on 03/08/2025.
//

import AppKit
import SwiftUI
import NookDesign
import NookUI
import NookWeb
import NookSettings

struct ExtensionsSettingsView: View {
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(TabsController.self) private var tabs
    @ObservedObject var extensionManager: ExtensionManager
    /// The extension sets in use and the one shown, for the picker once there is more than one.
    var sets: [ExtensionSetChoice] = []
    var shownSet: Binding<UUID>?
    @State private var showingInstallDialog = false
    @State private var safariExtensions: [ExtensionManager.SafariExtensionInfo] = []
    @State private var isScanningSafari = false
    @State private var showSafariSection = false

    var body: some View {
        Form {
            // Tidied (owner, 2026-12-15): Install is a row's button, not a card of its own, and
            // the empty state is that row alone.
            Section {
                LabeledContent(extensionManager.installedExtensions.isEmpty ? "No extensions installed" : "Add another extension") {
                    Button("Install Extension…") {
                        extensionManager.showExtensionInstallDialog()
                    }
                    .buttonStyle(SettingsPillButtonStyle(prominent: true))
                }
            } header: {
                Text("Extensions")
            }

            // A card for each extension (owner, 2026-12-15: one crowded row was messy): its
            // name with the on switch, Private Browsing, then Remove.
            ForEach(extensionManager.installedExtensions, id: \.id) { ext in
                Section {
                    ExtensionRowView(extension: ext, extensionManager: extensionManager)
                        .environmentObject(browserManager)
                }
            }

            Section {
                LabeledContent("Web extensions from Safari apps on this Mac") {
                    if isScanningSafari {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Button("Scan Again") {
                            scanForSafariExtensions()
                        }
                    }
                }

                if showSafariSection {
                    if safariExtensions.isEmpty {
                        Text("None found.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(safariExtensions) { ext in
                            SafariExtensionRowView(
                                info: ext,
                                // A copy from before stable IDs can be installed again from here, which moves it to its real id.
                                isAlreadyInstalled: extensionManager.installedExtensions.contains(where: {
                                    $0.id == ext.id || ($0.name == ext.name && UUID(uuidString: $0.id) == nil)
                                }),
                                onInstall: {
                                    installSafariExtension(ext)
                                }
                            )
                        }
                    }
                }
            } header: {
                Text("Safari Extensions")
            }
        }
        .settingsForm()
        .onAppear {
            if safariExtensions.isEmpty && !isScanningSafari {
                scanForSafariExtensions()
            }
        }
    }

    private func scanForSafariExtensions() {
        isScanningSafari = true
        showSafariSection = true
        Task {
            let found = await extensionManager.discoverSafariExtensions()
            await MainActor.run {
                safariExtensions = found
                isScanningSafari = false
            }
        }
    }

    private func installSafariExtension(_ info: ExtensionManager.SafariExtensionInfo) {
        extensionManager.installSafariExtension(info) { result in
            switch result {
            case .success(let ext):
                // Remove from available list since it's now installed
                safariExtensions.removeAll { $0.id == info.id }
                _ = ext // suppress unused warning
            case .failure(.cancelled):
                break
            case .failure(let error):
                let alert = NSAlert()
                alert.messageText = "Failed to Install Safari Extension"
                alert.informativeText = error.localizedDescription
                alert.alertStyle = .warning
                alert.addButton(withTitle: "OK")
                alert.runModal()
            }
        }
    }
}

// MARK: - Safari Extension Row

private struct SafariExtensionRowView: View {
    let info: ExtensionManager.SafariExtensionInfo
    let isAlreadyInstalled: Bool
    let onInstall: () -> Void

    var body: some View {
        HStack(spacing: NookDesign.Spacing.lg) {
            Image(systemName: "safari")
                .font(NookDesign.Font.titleLarge)
                .foregroundStyle(.blue)
                .frame(
                    width: NookDesign.Size.settingsIcon,
                    height: NookDesign.Size.settingsIcon
                )

            VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
                Text(info.name)
                    .font(NookDesign.Font.label)
                    .lineLimit(1)
                Text(info.appPath.lastPathComponent)
                    .font(NookDesign.Font.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            if isAlreadyInstalled {
                Text("Installed")
                    .font(NookDesign.Font.caption)
                    .foregroundStyle(.secondary)
            } else {
                Button("Install") {
                    onInstall()
                }
                .buttonStyle(SettingsPillButtonStyle())
            }
        }
    }
}

// MARK: - Installed Extension Row

private struct ExtensionRowView: View {
    let `extension`: InstalledExtension
    /// The extension set this row's extension is installed in.
    let extensionManager: ExtensionManager
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(\.nookSettings) private var settings

    var body: some View {
        Toggle(isOn: Binding(
            get: { `extension`.isEnabled },
            set: { $0 ? extensionManager.enableExtension(`extension`.id) : extensionManager.disableExtension(`extension`.id) }
        )) {
            HStack(spacing: NookDesign.Spacing.md) {
                icon
                VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
                    Text(`extension`.name)
                        .font(NookDesign.Tab.font)
                        .lineLimit(1)
                    Text(details)
                        .font(NookDesign.Font.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .accessibilityLabel(`extension`.name)

        // Its button at the sidebar's foot; This Page no longer lists extensions (2026-12-15).
        Toggle("Show in Sidebar", isOn: Binding(
            get: { settings.pinnedExtensionIDs.contains(`extension`.id) },
            set: { on in
                settings.pinnedExtensionIDs.removeAll { $0 == `extension`.id }
                if on { settings.pinnedExtensionIDs.append(`extension`.id) }
            }
        ))

        Toggle("Allow in Private Browsing", isOn: Binding(
            get: { `extension`.allowsPrivateBrowsing },
            set: { extensionManager.setAllowsPrivateBrowsing(`extension`.id, allowed: $0) }
        ))

        Button("Remove", role: .destructive) {
            extensionManager.uninstallExtension(`extension`.id)
        }
        .buttonStyle(SettingsPillButtonStyle())
        .accessibilityLabel("Remove \(`extension`.name)")
    }

    private var details: String {
        ["v\(`extension`.version)", `extension`.description].compactMap { $0 }.joined(separator: " · ")
    }

    private var icon: some View {
        Group {
            if let iconPath = `extension`.iconPath, let nsImage = NSImage(contentsOfFile: iconPath) {
                Image(nsImage: nsImage)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            } else {
                Image(systemName: "puzzlepiece.extension")
                    .font(NookDesign.Font.titleLarge)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: NookDesign.Size.settingsIcon, height: NookDesign.Size.settingsIcon)
        .clipShape(NookDesign.Radius.shape(NookDesign.Radius.sm))
    }
}

/// Settings > Extensions for one extension set, the active window's until another is picked.
struct ExtensionSetsSettingsView: View {
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(TabsController.self) private var tabs
    @Environment(\.nookSettings) private var settings
    @State private var picked: UUID?

    var body: some View {
        let registry = ExtensionSetRegistry.shared
        let sets = settings.extensionSets.choices(profiles: tabs.profiles.map(\.id), defaultSet: registry.defaultSetID)
        let active = browserManager.windowRegistry?.activeWindow.map(registry.setID(for:))
        // Only a set a profile uses is shown: asking for any other id would create it.
        let set = [picked, active].compactMap { $0 }.first { id in sets.contains { $0.set == id } }
            ?? sets.first?.set ?? registry.defaultSetID
        ExtensionsSettingsView(
            extensionManager: registry.manager(forSet: set),
            sets: sets,
            shownSet: Binding(get: { set }, set: { picked = $0 })
        )
        .id(set)
    }
}
