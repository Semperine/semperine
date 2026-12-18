// Licensed under GPL-3.0. See LICENSE.
//
//  General.swift
//  Nook
//
//  Created by Maciek Bagiński on 07/12/2025.
//

import SwiftUI
#if os(macOS)
import AppKit
#endif
import NookDesign
import NookSettings
import NookSync
import NookWeb

public struct SettingsGeneralTab: View {
    @Environment(TabsController.self) private var tabs
    @Environment(NookSettingsService.self) var nookSettings
    @State private var showingAddEngine = false
    @State private var showingDeleteSyncData = false

    private var syncStatusText: String {
        guard nookSettings.syncEnabled, let engine = tabs.syncEngine else { return "Off" }
        switch engine.status {
        case .off: return "Off"
        case .noAccount: return "No iCloud account"
        case .syncing: return "Syncing…"
        case .synced: return "Synced"
        case .quotaExceeded: return "iCloud storage is full"
        case .error(let message): return message
        }
    }

    /// True when another screen's form hosts these sections, as the phone's one-page Settings does.
    private let embedded: Bool

    public init(embedded: Bool = false) { self.embedded = embedded }

    /// The provider list, shared by both platforms' spellings of the row.
    @ViewBuilder
    private func searchEnginePicker(_ settings: NookSettingsService) -> some View {
        @Bindable var settings = settings
        Picker("Default search engine", selection: $settings.searchEngineId) {
            ForEach(SearchProvider.choices) { provider in
                Text(provider.displayName).tag(provider.rawValue)
            }
            ForEach(nookSettings.customSearchEngines) { engine in
                Text(engine.name).tag(engine.id.uuidString)
            }
        }
    }

    /// The phone's row has room for a few words beside its label; the footer spells the choice out.
    private func startupName(_ mode: StartupLoadMode) -> String {
        #if os(iOS)
        switch mode {
        case .nothing: return "Last Tab"
        case .favorites: return "Favorites"
        case .favoritesAndSpace: return "All Tabs"
        }
        #else
        return mode.displayName
        #endif
    }

    public var body: some View {
        @Bindable var settings = nookSettings
        SettingsFormShell(embedded: embedded) {
            // The default browser and the search engine share one card (owner, 2026-12-15:
            // tidy Settings; each had a card of one row).
            Section {
                #if os(macOS)
                DefaultBrowserRow()
                LabeledContent("Search engine") {
                    HStack(spacing: NookDesign.Spacing.md) {
                        searchEnginePicker(settings)
                            .settingsMenuPill()
                        Button {
                            showingAddEngine = true
                        } label: {
                            Image(systemName: "plus")
                        }
                        .accessibilityLabel("Add Search Engine")
                        .help("Add Search Engine")
                        .buttonStyle(SettingsCircleButtonStyle())
                    }
                }
                #else
                // A picker inside a LabeledContent's trailing slot gets squeezed
                // to "G...gle" at phone width. The Form's own picker row does not,
                // so the add button takes a row of its own.
                searchEnginePicker(settings)
                Button("Add Search Engine…") { showingAddEngine = true }
                #endif

                if let selected = nookSettings.customSearchEngines.first(where: { $0.id.uuidString == nookSettings.searchEngineId }) {
                    LabeledContent(selected.name) {
                        Button("Remove", role: .destructive) {
                            nookSettings.customSearchEngines.removeAll { $0.id == selected.id }
                            nookSettings.searchEngineId = SearchProvider.google.rawValue
                        }
                    }
                }
            } header: {
                #if os(macOS)
                Text("Browser")
                #else
                Text("Search")
                #endif
            }

            Section {
                #if os(macOS)
                Toggle("Translate pages to \(PageSession.translationTargetName) automatically", isOn: $settings.translateAutomatically)
                Toggle("Keep videos playing when you switch tabs", isOn: $settings.autoPictureInPicture)
                #endif
                #if os(macOS)
                Toggle("Warn before quitting", isOn: $settings.askBeforeQuit)
                #endif
            } header: {
                Text("Browsing")
            }

            Section {
                Toggle("Sync with iCloud", isOn: Binding(
                    get: { nookSettings.syncEnabled },
                    set: { enabled in
                        nookSettings.syncEnabled = enabled
                        if enabled {
                            tabs.syncEngine?.start()
                        } else {
                            tabs.syncEngine?.stop(discardState: false)
                        }
                    }
                ))
                // Status only while syncing: off, the switch says it.
                if nookSettings.syncEnabled {
                    LabeledContent("Status") {
                        Text(syncStatusText)
                            .foregroundStyle(.secondary)
                    }
                }
                LabeledContent("Data in iCloud") {
                    Button("Delete…", role: .destructive) {
                        showingDeleteSyncData = true
                    }
                }
            } header: {
                Text("iCloud")
            } footer: {
                Text("Favorites, pinned tabs and folders stay the same on all your devices, and each shares its open tabs with the others. Private windows never sync.")
                    .settingsFooter()
            }

        }
        .settingsForm()
        .confirmationDialog(
            "Delete all Semperine data from iCloud?",
            isPresented: $showingDeleteSyncData
        ) {
            Button("Delete iCloud Data", role: .destructive) {
                nookSettings.syncEnabled = false
                Task { await tabs.syncEngine?.deleteCloudData() }
            }
        } message: {
            Text("Sync turns off and every synced tab is removed from your iCloud account. Nothing on this device is deleted.")
        }
        .sheet(isPresented: $showingAddEngine) {
            CustomSearchEngineEditor { newEngine in
                nookSettings.customSearchEngines.append(newEngine)
            }
        }
    }
}

// MARK: - Default Browser

#if os(macOS)
/// Which app macOS opens web links in, and the request to make it this one.
@MainActor
public enum DefaultBrowser {
    private static func handlesScheme(_ scheme: String) -> Bool {
        guard let probe = URL(string: "\(scheme)://example.com"),
              let handler = NSWorkspace.shared.urlForApplication(toOpen: probe) else { return false }
        return handler.resolvingSymlinksInPath().path == Bundle.main.bundleURL.resolvingSymlinksInPath().path
    }

    public static var isThisApp: Bool { handlesScheme("https") }

    /// macOS asks the person to confirm, and `completion` runs once they have answered.
    /// Agreeing for http normally moves https with it; https is asked for only if it did not.
    public static func makeThisApp(completion: (@MainActor () -> Void)? = nil) {
        let app = Bundle.main.bundleURL
        NSWorkspace.shared.setDefaultApplication(at: app, toOpenURLsWithScheme: "http") { _ in
            Task { @MainActor in
                guard handlesScheme("http"), !handlesScheme("https") else {
                    completion?()
                    return
                }
                NSWorkspace.shared.setDefaultApplication(at: app, toOpenURLsWithScheme: "https") { _ in
                    Task { @MainActor in completion?() }
                }
            }
        }
    }
}

private struct DefaultBrowserRow: View {
    @State private var isDefault = false

    var body: some View {
        Group {
            if isDefault {
                // A white check on the accent (owner, 2026-12-15).
                LabeledContent("Semperine is your default browser") {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(NookDesign.Surface.accent, in: Circle())
                        .accessibilityHidden(true)
                }
            } else {
                LabeledContent("Semperine is not your default browser") {
                    Button("Make Default") {
                        DefaultBrowser.makeThisApp { isDefault = DefaultBrowser.isThisApp }
                    }
                }
            }
        }
        // The default can change in System Settings or another browser while this pane is open.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            isDefault = DefaultBrowser.isThisApp
        }
        .onAppear { isDefault = DefaultBrowser.isThisApp }
    }
}
#endif

// MARK: - Custom Search Engine Editor

struct CustomSearchEngineEditor: View {
    let onSave: (CustomSearchEngine) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name: String = ""
    @State private var urlTemplate: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: NookDesign.Spacing.xl) {
            Text("Add Custom Search Engine")
                .font(NookDesign.Font.heading)

            Form {
                Section {
                    TextField("Name (e.g. Startpage)", text: $name)
                    TextField("URL Template (use %@ for query)", text: $urlTemplate)
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(SettingsPillButtonStyle())
                Button("Save") {
                    let engine = CustomSearchEngine(
                        name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                        urlTemplate: urlTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
                    )
                    onSave(engine)
                    dismiss()
                }
                .buttonStyle(SettingsPillButtonStyle(prominent: true))
                .disabled(name.isEmpty || urlTemplate.isEmpty)
            }
        }
        .padding(NookDesign.Spacing.xxl)
        .frame(width: NookDesign.Size.sheetSmallWidth)
    }
}
