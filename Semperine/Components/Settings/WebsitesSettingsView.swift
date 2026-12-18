// Licensed under GPL-3.0. See LICENSE.
//
//  WebsitesSettingsView.swift
//  Semperine
//
//  The site in front's own settings, moved out of This Page (owner, 2026-12-15: "have
//  permissions be part of the main settings menu, keep this thing clean… find, share, and
//  translate are all I really want on this menu! The rest should be neatly in settings"):
//  protections, Lockdown, what the site may use, and Forget This Site.
//

import AppKit
import NookBlocker
import NookDesign
import NookSettings
import NookUI
import NookWeb
import SwiftUI

struct WebsitesSettingsView: View {
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(\.nookSettings) var settings

    @State private var coveringRule: String?
    @State private var lockedDown = false
    @State private var camera = SitePermissionPolicy.ask
    @State private var microphone = SitePermissionPolicy.ask
    @State private var location = SitePermissionPolicy.ask
    @State private var allowsPopups = false
    @State private var autoplay = SiteAutoplay.allowAll
    @State private var keepsVideo = false
    @State private var forgetting = false

    /// The regular window last in front; a private window's sites keep nothing.
    private var window: BrowserWindowState? {
        guard let registry = browserManager.windowRegistry else { return nil }
        if let active = registry.activeWindow, !active.isIncognito { return active }
        return registry.mostRecentRegularWindow
    }

    private var session: PageSession? {
        window.flatMap { browserManager.tabs.selectedSession(in: $0) }
    }

    /// The page's host when it is a web page; nothing for blank and internal pages.
    private var host: String? {
        guard let url = session?.url, ["http", "https"].contains(url.scheme?.lowercased()) else { return nil }
        return url.host()
    }

    private var siteName: String {
        guard let host else { return "this site" }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    var body: some View {
        Form {
            if let host, let session {
                Section {
                    Toggle(isOn: Binding(get: { coveringRule == nil }, set: { on in
                        browserManager.contentBlockerManager.allowDomain(coveringRule ?? host.lowercased(), allowed: !on)
                        coveringRule = AllowlistRule.covering(host, in: settings.adBlockerWhitelist)
                        session.refresh()
                    })) {
                        label("Protections", detail: "Blocks ads and trackers, fingerprinting and link tracking here.")
                    }
                    // Turned off by a rule for a parent domain, which Blocking's list changes.
                    .disabled(coveringRule.map { $0 != host.lowercased() } ?? false)
                    Toggle(isOn: Binding(get: { lockedDown }, set: { on in
                        lockedDown = on
                        settings.setLockdown(on, for: host)
                        // The mode is chosen per navigation, so it takes hold on the next load.
                        session.refresh()
                    })) {
                        label("Lockdown", detail: "Turns off the web features attacks lean on, such as WebAssembly and WebGL.")
                    }
                } header: {
                    Text(siteName)
                }

                Section("Permissions") {
                    policyRow("Camera", .camera, $camera, host: host)
                    policyRow("Microphone", .microphone, $microphone, host: host)
                    policyRow("Location", .location, $location, host: host)
                    // Nothing prompts for a pop-up: Block, the default, or Allow, on https only.
                    SettingsMenuRow(SitePermission.popups.label, selection: Binding(get: { allowsPopups }, set: {
                        allowsPopups = $0
                        settings.setPermission(.popups, to: $0 ? .allow : .ask, for: host)
                    })) {
                        Text(SitePermissionPolicy.block.label).tag(false)
                        Text(SitePermissionPolicy.allow.label).tag(true)
                    }
                    .disabled(session.url.scheme?.lowercased() != "https")
                    SettingsMenuRow("Autoplay", selection: Binding(get: { autoplay }, set: {
                        autoplay = $0
                        settings.setAutoplay($0, for: host)
                    })) {
                        ForEach(SiteAutoplay.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    Toggle("Keep Video Playing", isOn: Binding(get: { videoAllowed(host) && keepsVideo }, set: {
                        keepsVideo = $0
                        settings.setAutoPictureInPicture($0, for: host)
                    }))
                    .disabled(!videoAllowed(host))
                }

                Section {
                    LabeledContent {
                        Button("Forget This Site", role: .destructive) { forgetting = true }
                    } label: {
                        label("Forget \(siteName)", detail: "Its cookies, storage and history go, so you are signed out there, and its tab closes.")
                    }
                }
            } else {
                Section {
                    Text("Open a website, then come back here to change its settings.")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .settingsForm()
        .onAppear(perform: load)
        .onChange(of: host) { _, _ in load() }
        .alert("Forget \(siteName)?", isPresented: $forgetting) {
            Button("Forget This Site", role: .destructive, action: forget)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Its cookies, storage and history go, so you are signed out there, and this tab closes.")
        }
    }

    private func label(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: NookDesign.Spacing.xxs) {
            Text(title)
            Text(detail)
                .font(NookDesign.Font.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func policyRow(_ title: String, _ permission: SitePermission,
                           _ value: Binding<SitePermissionPolicy>, host: String) -> some View {
        SettingsMenuRow(title, selection: Binding(get: { value.wrappedValue }, set: {
            value.wrappedValue = $0
            settings.setPermission(permission, to: $0, for: host)
        })) {
            ForEach(SitePermissionPolicy.allCases, id: \.self) { Text($0.label).tag($0) }
        }
    }

    /// Feeds never move to picture in picture on their own, whatever is chosen.
    private func videoAllowed(_ host: String) -> Bool {
        URL(string: "https://\(host)").map(PiPManager.allowsAutomatic) ?? true
    }

    private func load() {
        guard let host else { return }
        coveringRule = AllowlistRule.covering(host, in: settings.adBlockerWhitelist)
        lockedDown = settings.lockdown(for: host)
        camera = settings.permission(.camera, for: host)
        microphone = settings.permission(.microphone, for: host)
        location = settings.permission(.location, for: host)
        allowsPopups = settings.permission(.popups, for: host) == .allow
        autoplay = settings.autoplay(for: host)
        keepsVideo = settings.autoPictureInPicture(for: host)
    }

    /// After DuckDuckGo's Fire Button, for one site: its data in every space and its history,
    /// then the tab, whose page still holds the site.
    private func forget() {
        guard let session, let host else { return }
        let tabs = browserManager.tabs, itemID = session.itemID
        Task {
            await tabs.forgetSite(host)
            tabs.close(itemID)
        }
    }
}
