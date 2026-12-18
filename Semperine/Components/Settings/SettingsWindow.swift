// Licensed under GPL-3.0. See LICENSE.
//
//  SettingsWindow.swift
//  Nook
//
//  Created by Bain Gurley on 26/03/2026.
//

import SwiftUI
import NookDesign
import NookUI

struct SettingsWindow: View {
    @EnvironmentObject var browserManager: BrowserManager
    @EnvironmentObject var gradientColorManager: GradientColorManager
    @Environment(\.nookSettings) var nookSettings

    private let windowSize = CGSize(width: 780, height: 540)
    @State private var query = ""
    @State private var paths: [SettingsTabs: [SettingsSubPane]] = [:]

    var body: some View {
        let navigation = SettingsNavigation.shared
        let tab = navigation.currentSettingsTab
        // A sidebar pick lands on the tab's root, like System Settings.
        let selection = Binding(
            get: { navigation.currentSettingsTab },
            set: { paths[$0] = []; navigation.currentSettingsTab = $0 }
        )
        // A fixed sidebar beside the page, not a NavigationSplitView, whose sidebar is glass.
        HStack(spacing: 0) {
            SettingsSidebar(selection: selection, query: $query)
            Divider()
            SettingsDetailPane(
                tab: tab,
                path: Binding(get: { paths[tab] ?? [] }, set: { paths[tab] = $0 })
            )
            .environmentObject(browserManager)
            .environmentObject(gradientColorManager)
            // Rebuilds the pane per tab so each opens scrolled to the top.
            .id(tab)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        // System Settings is resizable and remembers its size; a fixed frame is not.
        .frame(minWidth: windowSize.width, minHeight: windowSize.height)
        // The phone's sheet ground under the forms, not AppKit's neutral grey.
        .scrollContentBackground(.hidden)
        .background(NookDesign.Surface.sheet)
        .background(UnifiedToolbarWindow())
    }
}

/// The Settings scene ignores `.windowToolbarStyle` and lays its toolbar out in the old two-row
/// preference style. System Settings' single row (the title inline, traffic
/// lights 26pt in from the corner) needs the style set on the window itself.
private struct UnifiedToolbarWindow: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Probe() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // SwiftUI installs the toolbar after the view lands, so wait one turn.
            guard let window else { return }
            DispatchQueue.main.async {
                window.toolbarStyle = .unified
                // Nothing typed into on opening: the search field waits for a click.
                window.makeFirstResponder(nil)
            }
        }
    }
}

// MARK: - Sidebar

private struct SettingsSidebar: View {
    @Binding var selection: SettingsTabs
    @Binding var query: String
    @EnvironmentObject var browserManager: BrowserManager

    private let sidebarWidth: CGFloat = 230

    var body: some View {
        VStack(spacing: NookDesign.Spacing.md) {
            SidebarMenuSearchField(prompt: "Search", text: $query)
            ScrollView {
                VStack(alignment: .leading, spacing: NookDesign.Spacing.rowGap) {
                    ForEach(Array(SettingsTabs.sidebarGroups.enumerated()), id: \.offset) { _, group in
                        let tabs = group.tabs.filter { tab in
                            guard tab.matches(query) else { return false }
                            return tab != .extensions || browserManager.extensionManager != nil
                        }
                        if !tabs.isEmpty {
                            // A group header reads as a filter label while searching, so it goes.
                            if let title = group.title, query.isEmpty {
                                Text(title)
                                    .font(NookDesign.Font.captionStrong)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, NookDesign.Spacing.rowPadding)
                                    .padding(.top, NookDesign.Spacing.sectionGap)
                            }
                            ForEach(tabs, id: \.self) { tab in
                                SettingsSidebarRow(tab: tab, isSelected: selection == tab) {
                                    selection = tab
                                }
                            }
                        }
                    }
                }
            }
            .scrollIndicators(.never)
        }
        .padding(NookDesign.Spacing.sidebarInset)
        .frame(width: sidebarWidth)
    }
}

/// A settings tab in the sidebar, drawn exactly like a tab in the browser's sidebar: a bare
/// glyph, no coloured chip (owner, 2026-12-13: the grey chips "look terrible").
private struct SettingsSidebarRow: View {
    let tab: SettingsTabs
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: NookDesign.Spacing.md) {
                Image(systemName: tab.icon)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(isSelected || isHovering ? .primary : .secondary)
                    .frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
                Text(tab.name)
                    .font(NookDesign.Tab.font)
                    .foregroundStyle(.primary)
                    .opacity(isSelected || isHovering ? 1 : NookDesign.Tab.restingTitleOpacity)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, NookDesign.Spacing.rowPadding)
            .frame(height: NookDesign.Tab.height)
            .contentShape(NookDesign.Radius.shape(NookDesign.Radius.md))
            .nookTabSurface(selected: isSelected, hovered: isHovering)
        }
        .buttonStyle(.plain)
        .animation(NookDesign.Motion.hover(isHovering), value: isHovering)
        .onHoverTracking { isHovering = $0 }
    }
}

// MARK: - Sub-Panes

/// Pages shown in place of a tab's own page.
enum SettingsSubPane: Hashable {
    case cookies
    case cache

    @MainActor @ViewBuilder
    func view(_ browserManager: BrowserManager) -> some View {
        switch self {
        case .cookies: CookieManagementView(cookieManager: browserManager.cookieManager)
        case .cache: CacheManagementView(cacheManager: browserManager.cacheManager)
        }
    }
}

extension EnvironmentValues {
    @Entry var showSettingsSubPane: (SettingsSubPane) -> Void = { _ in }
}

// MARK: - Detail Pane

private struct SettingsDetailPane: View {
    let tab: SettingsTabs
    @Binding var path: [SettingsSubPane]
    @EnvironmentObject var browserManager: BrowserManager

    var body: some View {
        NavigationStack {
            Group {
                if let pane = path.last {
                    pane.view(browserManager)
                } else {
                    tabPage
                        .navigationTitle(tab.name)
                }
            }
            .environment(\.showSettingsSubPane) { path.append($0) }
            // No back and forward (owner, 2026-12-15: tidy Settings): every page is one click
            // away in the sidebar. The title bar is solid, so rows never show through it.
            .toolbarBackground(NookDesign.Surface.sheet, for: .windowToolbar)
            .toolbarBackgroundVisibility(.visible, for: .windowToolbar)
        }
    }

    @ViewBuilder
    private var tabPage: some View {
        switch tab {
        case .general:
            SettingsGeneralTab()
        case .appearance:
            SettingsAppearanceTab()
        case .privacy:
            PrivacySettingsView(
                cookieManager: browserManager.cookieManager,
                cacheManager: browserManager.cacheManager
            )
        case .websites:
            WebsitesSettingsView()
        case .shortcuts:
            ShortcutsSettingsView()
        case .extensions:
            if browserManager.extensionManager != nil {
                ExtensionSetsSettingsView()
            }
        }
    }
}
