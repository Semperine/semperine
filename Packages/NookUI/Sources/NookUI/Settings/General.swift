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
    @State private var showingAddSite = false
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
            #if os(macOS)
            Section {
                DefaultBrowserRow()
            }

            // Quitting is a macOS-only concept.
            Section {
                Toggle("Warn before quitting Semperine", isOn: $settings.askBeforeQuit)
                    .disabled(true)
            }

            Section {
                Toggle("Keep videos playing in the sidebar", isOn: $settings.autoPictureInPicture)
            } footer: {
                Group {
                Text("Leaving a tab with a playing video moves it into a small window above the sidebar media controls.")
            }
                .settingsFooter()
            }
            #endif

            #if os(macOS)
            Section {
                Picker("Links from other apps open in", selection: $settings.externalLinksInMiniWindow) {
                    Text("Mini window").tag(true)
                    Text("New tab").tag(false)
                }
                Toggle("Allow semperine:// links", isOn: $settings.allowNookURLs)
            } footer: {
                Group {
                Text("semperine:// links let launchers like Raycast and Alfred open pages and search.")
            }
                .settingsFooter()
            }
            #endif

            #if os(macOS)
            Section {
                Toggle("Translate pages automatically", isOn: $settings.translateAutomatically)
            } footer: {
                Group {
                Text("Pages in another language are translated on this Mac as they load. Show Original keeps a site in its own language until you quit.")
            }
                .settingsFooter()
            }
            #endif

            Section {
                Toggle("Nest tabs opened from links", isOn: $settings.nestTabsFromLinks)
            } footer: {
                Group {
                Text("A tab opened from a link sits under the page that opened it, and Back returns to that page.")
            }
                .settingsFooter()
            }

            Section {
                Toggle("Sync favorites and pinned tabs with iCloud", isOn: Binding(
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
                LabeledContent("Status") {
                    Text(syncStatusText)
                        .foregroundStyle(.secondary)
                }
                Button("Delete iCloud Data…", role: .destructive) {
                    showingDeleteSyncData = true
                }
            } header: {
                Text("iCloud Sync")
            } footer: {
                Group {
                Text("Favorites and pinned tabs stay the same on every device signed into your iCloud account. Each device also lists its open tabs for your other devices to see. Private windows are never synced.")
            }
                .settingsFooter()
            }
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

            Section {
                Picker("Tab Management", selection: Binding(
                    get: { nookSettings.tabManagementMode },
                    set: { nookSettings.tabManagementMode = $0 }
                )) {
                    ForEach(TabManagementMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }

                Picker("On Startup", selection: Binding(
                    get: { nookSettings.startupLoadMode },
                    set: { nookSettings.startupLoadMode = $0 }
                )) {
                    ForEach(StartupLoadMode.allCases) { mode in
                        Text(startupName(mode)).tag(mode)
                    }
                }

                Button("Unload All Inactive Tabs") {
                    tabs.unloadAllHidden()
                }
            } header: {
                Text("Performance")
            } footer: {
                Group {
                VStack(alignment: .leading, spacing: NookDesign.Spacing.xs) {
                    Label(
                        nookSettings.tabManagementMode.description,
                        systemImage: nookSettings.tabManagementMode.icon
                    )
                    Label(nookSettings.startupLoadMode.description, systemImage: "power")
                }
            }
                .settingsFooter()
            }

            Section {
                Picker("Archive tabs after", selection: $settings.archiveAfter) {
                    Text("12 hours").tag(12)
                    Text("24 hours").tag(24)
                    Text("7 days").tag(168)
                    Text("30 days").tag(720)
                    Text("Never").tag(0)
                }
            } footer: {
                Group {
                Text("Tabs you haven't opened in that long move to the Archive. Pinned tabs and favorites stay put.")
            }
                .settingsFooter()
            }

            Section {
                #if os(macOS)
                LabeledContent("Default search engine") {
                    HStack(spacing: NookDesign.Spacing.md) {
                        searchEnginePicker(settings)
                            .labelsHidden()

                        Button {
                            showingAddEngine = true
                        } label: {
                            Image(systemName: "plus")
                        }
                        .accessibilityLabel("Add Search Engine")
                        .help("Add Search Engine")
                        .buttonStyle(.bordered)
                        .controlSize(.small)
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
                    LabeledContent {
                        Button("Remove") {
                            nookSettings.customSearchEngines.removeAll { $0.id == selected.id }
                            nookSettings.searchEngineId = SearchProvider.google.rawValue
                        }
                        .foregroundStyle(.red)
                        .buttonStyle(.plain)
                    } label: {
                        Text(selected.name)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Search")
            }

            Section {
                ForEach(nookSettings.siteSearchEntries) { entry in
                    LabeledContent {
                        HStack(spacing: NookDesign.Spacing.md) {
                            Text(entry.domain)
                                .foregroundStyle(.secondary)
                            Button {
                                nookSettings.siteSearchEntries.removeAll { $0.id == entry.id }
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundStyle(.red)
                            }
                            .buttonStyle(.plain)
                        }
                    } label: {
                        Label {
                            Text(entry.name)
                        } icon: {
                            Circle()
                                .fill(entry.color)
                                .frame(
                                    width: NookDesign.Size.statusDot,
                                    height: NookDesign.Size.statusDot
                                )
                        }
                    }
                }

                Button {
                    showingAddSite = true
                } label: {
                    Label("Add Site", systemImage: "plus")
                }

                Button("Reset to Defaults") {
                    nookSettings.siteSearchEntries = SiteSearchEntry.defaultSites
                }
            } header: {
                Text("Site Search")
            } footer: {
                Group {
                Text("Type a prefix in the command palette and press Tab to search a site directly.")
            }
                .settingsFooter()
            }

            #if os(macOS)
            Section {
                Toggle("Developer Mode", isOn: $settings.developerModeEnabled)
                    .onChange(of: settings.developerModeEnabled) { _, on in tabs.setDeveloperMode(on) }
            } footer: {
                Group {
                Text("Shows the developer bar and the console, network and performance panels.")
            }
                .settingsFooter()
            }
            #endif
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showingAddSite) {
            SiteSearchEntryEditor(entry: nil) { newEntry in
                nookSettings.siteSearchEntries.append(newEntry)
            }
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
                Text("Semperine is your default browser")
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
                    .buttonStyle(.bordered)
                Button("Save") {
                    let engine = CustomSearchEngine(
                        name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                        urlTemplate: urlTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
                    )
                    onSave(engine)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(name.isEmpty || urlTemplate.isEmpty)
            }
        }
        .padding(NookDesign.Spacing.xxl)
        .frame(width: NookDesign.Size.sheetSmallWidth)
    }
}
