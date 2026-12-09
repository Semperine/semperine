// Licensed under GPL-3.0. See LICENSE.
//
//  SettingsPage.swift
//  NookiOS
//
//  The phone's Settings, a page of the one sheet (HubSheet), kept to what a person
//  changes, in named cards: what is kept out, how it browses, the gestures, and the
//  two ways to wipe what it has kept. The Mac's panes stay on the Mac.
//

import SwiftUI
import NookBlocker
import NookDesign
import NookSettings
import NookUI
import NookWeb

struct SettingsPage: View {
    /// Back to the tabs page of the same sheet.
    let onBack: () -> Void
    /// How tall the page's content is, so the sheet can be exactly that tall and no taller.
    @Binding var contentHeight: CGFloat

    @EnvironmentObject private var model: BrowserModel
    @Environment(\.dismiss) private var dismiss
    @Environment(TabsController.self) private var tabs
    @Environment(NookSettingsService.self) private var settings

    @AppStorage("phone.twoFingerAddress") private var twoFingerAddress = true
    @AppStorage(BrowserModel.privateLockKey) private var privateLocks = true
    @AppStorage(BrowserModel.privateLifetimeKey) private var privateLifetime = 10
    @AppStorage(BrowserModel.autoClearKey) private var autoClearAfter = -1
    @AppStorage(PasswordSaving.enabledKey) private var offersPasswords = true
    @State private var showingClearHistory = false
    @State private var showingClearWebsiteData = false
    @State private var showingDeleteSync = false


    var body: some View {
        @Bindable var settings = settings
        ScrollView {
            VStack(spacing: NookDesign.Spacing.xl) {
                HStack(spacing: NookDesign.Spacing.lg) {
                    SheetCircle(symbol: "chevron.left", label: "Back", action: onBack)
                    Text("Settings")
                        .font(NookDesign.Font.titleLarge)
                    Spacer()
                    SheetCircle(symbol: "xmark", label: "Close") { model.sheet = nil }
                }

                SheetHeader("Privacy")
                SheetCard {
                    SheetRow(symbol: "shield.lefthalf.filled", title: "Block Ads") {
                        Toggle("Block Ads", isOn: Binding(
                            get: { settings.adBlockerEnabled },
                            set: {
                                settings.adBlockerEnabled = $0
                                // Private tabs stay blocked while they are open.
                                model.blocker.setEnabled($0 || model.privateWindow != nil)
                            }
                        ))
                        .labelsHidden()
                    }
                    SheetRule()
                    SheetRow(symbol: "rectangle.badge.xmark", title: "Hide Cookie Popups") {
                        Toggle("Hide Cookie Popups", isOn: Binding(
                            get: { settings.adBlockerEnabled && hasList(NookSettingsService.cookieFilterLists[0]) },
                            set: { setLists(NookSettingsService.cookieFilterLists, on: $0) }
                        ))
                        .labelsHidden()
                    }
                    .disabled(!settings.adBlockerEnabled)
                    .opacity(settings.adBlockerEnabled ? 1 : 0.45)
                    SheetRule()
                    SheetRow(symbol: "icloud.fill", title: "iCloud Sync") {
                        if let syncDetail {
                            Text(syncDetail)
                                .font(NookDesign.Font.caption)
                                .fixedSize()
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Toggle("iCloud Sync", isOn: Binding(get: { settings.syncEnabled }, set: { setSync($0) }))
                            .labelsHidden()
                    }
                    SheetRule()
                    // A sign-in is offered to the Passwords app, which asks before it saves.
                    SheetRow(symbol: "key.fill", title: "Save Passwords") {
                        Toggle("Save Passwords", isOn: $offersPasswords).labelsHidden()
                    }
                }

                // Private tabs: always in memory only, out of history and sync, and blocked.
                // What can be chosen is how they are guarded once the app is left.
                SheetHeader("Private Browsing")
                SheetCard {
                    SheetRow(symbol: "lock.fill", title: "Lock with Face ID") {
                        Toggle("Lock with Face ID", isOn: $privateLocks).labelsHidden()
                    }
                    SheetRule()
                    choice("clock", "Close After") {
                        Picker("Close After", selection: $privateLifetime) {
                            Text("Leaving").tag(0)
                            Text("5 Minutes").tag(5)
                            Text("10 Minutes").tag(10)
                            Text("30 Minutes").tag(30)
                            Text("1 Hour").tag(60)
                            Text("Never").tag(-1)
                        }
                    }
                    if model.privateWindow != nil {
                        SheetRule()
                        button("xmark", "Close Private Tabs", tint: NookDesign.Surface.danger) {
                            withAnimation(BrowserModel.privateMotion) { model.closePrivate() }
                        }
                    }
                }

                SheetHeader("Browsing")
                SheetCard {
                    choice("circle.lefthalf.filled", "Appearance") {
                        Picker("Appearance", selection: $settings.appearanceMode) {
                            ForEach(AppearanceMode.allCases) { Text($0.displayName).tag($0) }
                        }
                    }
                    SheetRule()
                    choice("magnifyingglass", "Search") {
                        Picker("Search", selection: $settings.searchEngineId) {
                            ForEach(SearchProvider.choices) { Text($0.displayName).tag($0.rawValue) }
                            ForEach(settings.customSearchEngines) { Text($0.name).tag($0.id.uuidString) }
                        }
                    }
                    SheetRule()
                    SheetRow(symbol: "text.magnifyingglass", title: "Search Suggestions") {
                        Toggle("Search Suggestions", isOn: $settings.searchSuggestions).labelsHidden()
                    }
                    SheetRule()
                    SheetRow(symbol: "translate", title: "Translate Automatically") {
                        Toggle("Translate Automatically", isOn: $settings.translateAutomatically).labelsHidden()
                    }
                    SheetRule()
                    choice("power", "Open With") {
                        Picker("Open With", selection: $settings.startupLoadMode) {
                            Text("Last Tab").tag(StartupLoadMode.nothing)
                            Text("Favorites").tag(StartupLoadMode.favorites)
                            Text("All Tabs").tag(StartupLoadMode.favoritesAndSpace)
                        }
                    }
                    SheetRule()
                    choice("archivebox.fill", "Tidy Old Tabs") {
                        Picker("Tidy Old Tabs", selection: $settings.archiveAfter) {
                            Text("12 Hours").tag(12)
                            Text("1 Day").tag(24)
                            Text("7 Days").tag(168)
                            Text("30 Days").tag(720)
                            Text("Never").tag(0)
                        }
                    }
                }

                // The bar's own swipes and the double tap for the tabs are always there; this
                // one is on the page itself and can be turned off.
                SheetHeader("Gestures")
                SheetCard {
                    SheetRow(symbol: "hand.point.up.left", title: "Two Fingers: Search") {
                        Toggle("Two Fingers: Search", isOn: $twoFingerAddress).labelsHidden()
                    }
                }

                SheetHeader("Data")
                SheetCard {
                    button("clock.arrow.circlepath", "Clear History") { showingClearHistory = true }
                    SheetRule()
                    button("flame", "Clear Website Data") { showingClearWebsiteData = true }
                    SheetRule()
                    // The same clearing, on its own once the app has been away this long.
                    choice("timer", "Clear Data After") {
                        Picker("Clear Data After", selection: $autoClearAfter) {
                            Text("Leaving").tag(0)
                            Text("1 Hour").tag(60)
                            Text("1 Day").tag(1440)
                            Text("Never").tag(-1)
                        }
                    }
                    SheetRule()
                    button("icloud.slash", "Delete iCloud Data", tint: NookDesign.Surface.danger) { showingDeleteSync = true }
                }
                .confirmationDialog("Clear all browsing history on this iPhone?", isPresented: $showingClearHistory) {
                    Button("Clear History", role: .destructive) {
                        tabs.history?.clearAllHistory()
                        tabs.clearClosedTabs()
                        RecentSearches.shared.clear()
                        model.flash("History cleared.")
                    }
                }
                .confirmationDialog("Clear website data on this iPhone?", isPresented: $showingClearWebsiteData, titleVisibility: .visible) {
                    Button("Clear Website Data", role: .destructive) {
                        Task {
                            let count = await tabs.clearWebsiteData(keeping: tabs.keptHosts)
                            model.flash(count == 1 ? "1 site cleared." : "\(count) sites cleared.")
                        }
                    }
                } message: {
                    Text("Cookies and storage of every site go, so you are signed out of them. Sites in your favorites and pinned tabs are kept.")
                }
                .confirmationDialog("Delete all Semperine data from iCloud?", isPresented: $showingDeleteSync, titleVisibility: .visible) {
                    Button("Delete iCloud Data", role: .destructive) {
                        settings.syncEnabled = false
                        Task { await tabs.syncEngine?.deleteCloudData() }
                    }
                } message: {
                    Text("Sync turns off. Nothing on this iPhone is deleted.")
                }

                // What the app does with data, in plain words, and where to ask (App Review
                // guideline 5.1.1 wants the policy inside the app as well as on the store page).
                SheetHeader("About")
                SheetCard {
                    button("doc.plaintext", "Privacy Policy") { openSite("privacy") }
                    SheetRule()
                    button("globe", "Support") { openSite("support") }
                }

                // The version and the build Xcode Cloud numbered, to tell one TestFlight build from the next.
                Text(versionLine)
                    .font(NookDesign.Font.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .frame(maxWidth: .infinity)
                    .textSelection(.enabled)
            }
            .padding(.horizontal, NookDesign.Spacing.xxl)
            .padding(.top, NookDesign.Spacing.xxl + NookDesign.Spacing.md)
            .padding(.bottom, NookDesign.Spacing.xxl)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .toggleStyle(SwitchToggleStyle(tint: NookDesign.Surface.accent))
        .tint(.secondary)
    }

    // MARK: - Pieces

    private func choice<P: View>(_ symbol: String, _ title: String, @ViewBuilder picker: () -> P) -> some View {
        SheetRow(symbol: symbol, title: title) {
            picker()
                .labelsHidden()
                .pickerStyle(.menu)
        }
    }

    private func button(_ symbol: String, _ title: String, tint: Color = .primary, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            SheetRow(symbol: symbol, title: title, tint: tint)
        }
        .buttonStyle(BouncyPress(scale: 0.97))
    }

    /// A page of semperine.app in a new regular tab, Settings closed.
    private func openSite(_ path: String) {
        guard let url = URL(string: "https://semperine.app/\(path)") else { return }
        model.openFromOutside(url)
    }

    // MARK: - State

    private var versionLine: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "Version \(version) (\(build))"
    }

    private var syncDetail: String? {
        guard settings.syncEnabled, let engine = tabs.syncEngine else { return nil }
        switch engine.status {
        case .off: return nil
        case .noAccount: return "Signed Out"
        case .syncing: return "Syncing"
        case .synced: return nil
        case .quotaExceeded: return "Full"
        case .error: return "Paused"
        }
    }

    private func setSync(_ enabled: Bool) {
        settings.syncEnabled = enabled
        if enabled {
            tabs.syncEngine?.start()
        } else {
            tabs.syncEngine?.stop(discardState: false)
        }
    }

    private func hasList(_ filename: String) -> Bool {
        settings.enabledOptionalFilterLists.contains(filename)
    }

    private func setLists(_ filenames: [String], on: Bool) {
        for filename in filenames {
            if on {
                if !hasList(filename) { settings.enabledOptionalFilterLists.append(filename) }
            } else {
                settings.enabledOptionalFilterLists.removeAll { $0 == filename }
            }
        }
        model.blocker.filterListManager.enabledOptionalFilterListFilenames = Set(settings.enabledOptionalFilterLists)
        Task { await model.blocker.recompileFilterLists() }
    }
}
