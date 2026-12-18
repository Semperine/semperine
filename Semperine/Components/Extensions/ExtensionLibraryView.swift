// Licensed under GPL-3.0. See LICENSE.
//
//  ExtensionLibraryView.swift
//  Nook
//

import AppKit
import os
import SwiftUI
import WebKit

import NookBlocker
import NookDesign
import NookSettings
import NookWeb
import NookUI

struct ExtensionLibraryView: View {
    let browserManager: BrowserManager
    let windowState: BrowserWindowState
    let settings: NookSettingsService
    let onDismiss: () -> Void
    let onShowMoreMenu: () -> Void


    private let logger = Logger(subsystem: "com.nook.browser", category: "ExtensionLibrary")

    private var currentTab: PageSession? {
        browserManager.tabs.selectedSession(in: windowState)
    }

    private var currentHost: String? {
        currentTab?.url.host
    }

    private let width: CGFloat = 320
    private let columns = Array(repeating: GridItem(.flexible(), spacing: NookDesign.Spacing.sm), count: 4)


    /// The page's host when it is a web page; nothing for blank and internal pages.
    private var webHost: String? {
        guard let tab = currentTab, ["http", "https"].contains(tab.url.scheme?.lowercased()) else { return nil }
        return tab.url.host()
    }

    // The phone's This Page, at the pointer's size (owner, 2026-12-12: "make the Mac menus look
    // pretty much identical to the iPhone ones"): the title with Reload and Settings as circles,
    // Find, Share and Translate as tiles, then one card of what applies to this site. The Mac
    // keeps its site permissions in a card of their own, and its extensions when there are any.
    // Arc's Reader, Capture and Mute tiles, the Secure badge and the overflow menu are gone, and
    // the address bar's separate site settings button with them.
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            // Find, Share and Translate only (owner, 2026-12-15: "keep this thing clean");
            // the site's settings are Settings' Websites page, reached from the header.
            if let tab = currentTab {
                tiles(tab)
            }
        }
        .padding(12)
        .frame(width: width)
        .background(NookDesign.Surface.ground(private: windowState.isIncognito))
    }

    // MARK: - Header and tiles

    private var header: some View {
        HStack(spacing: NookDesign.Spacing.sm) {
            Text("This Page")
                .font(NookDesign.Font.titleLarge)
            Spacer(minLength: 0)
            if let tab = currentTab {
                MacSheetCircle(symbol: "arrow.clockwise", label: "Reload") {
                    tab.refresh()
                    onDismiss()
                }
            }
            if webHost != nil, currentTab?.isPrivate == false {
                MacSheetCircle(symbol: "slider.horizontal.3", label: "Website Settings") {
                    browserManager.openSettings(tab: .websites)
                    onDismiss()
                }
            }
        }
        .padding(.leading, NookDesign.Spacing.xs)
        .padding(.bottom, NookDesign.Spacing.xxs)
    }

    private func tiles(_ tab: PageSession) -> some View {
        HStack(spacing: NookDesign.Spacing.md) {
            Button {
                onDismiss()
                browserManager.showFindBar()
            } label: {
                MacToolTile(symbol: "magnifyingglass", title: "Find")
            }
            .buttonStyle(MacTilePress())

            Menu {
                Button("Copy Link", systemImage: "link") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(tab.addressForSharing.absoluteString, localOnly: tab.isPrivate)
                    onDismiss()
                }
                ShareLink(item: tab.addressForSharing) { Label("Share…", systemImage: "square.and.arrow.up") }
            } label: {
                MacToolTile(symbol: "square.and.arrow.up", title: "Share")
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(MacTilePress())

            // Translate has choices of its own, as on the phone: into the reader's language on
            // this Mac, or back to the original. Nothing leaves the Mac.
            Menu {
                Section("Translated on This Mac") {
                    if tab.isTranslated {
                        Button("Show Original", systemImage: "arrow.uturn.backward") {
                            tab.showOriginal()
                            onDismiss()
                        }
                    } else {
                        Button("Translate to \(PageSession.translationTargetName)", systemImage: "translate") {
                            tab.toggleTranslation()
                            onDismiss()
                        }
                    }
                }
            } label: {
                MacToolTile(symbol: "translate", title: tab.isTranslated ? "Translated" : "Translate")
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(MacTilePress())
            .disabled(!tab.canTranslate)
            .opacity(tab.canTranslate ? 1 : 0.4)
        }
    }

}

// MARK: - The phone's sheet parts, at the pointer's size

private let macSheetRadius: CGFloat = NookDesign.Radius.xl

/// A card of rows on the sheet ground, as the phone's `SheetCard`.
private struct MacSheetCard<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.nookPrivateSurfaces) private var isPrivate

    var body: some View {
        VStack(spacing: 0) { content }
            .background(NookDesign.Surface.raised(private: isPrivate), in: NookDesign.Radius.shape(macSheetRadius))
            .clipShape(NookDesign.Radius.shape(macSheetRadius))
    }
}

/// A grey glyph, a title, and whatever the row holds at the right.
private struct MacSheetRow<Trailing: View>: View {
    let symbol: String
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: NookDesign.Spacing.md + NookDesign.Spacing.xxs) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 20)
            Text(title)
                .font(NookDesign.Tab.font)
                .lineLimit(1)
                .fixedSize()
            Spacer(minLength: NookDesign.Spacing.md)
            trailing
        }
        .padding(.horizontal, 16)
        .frame(height: 48)
        .contentShape(Rectangle())
    }
}

private struct MacSheetRule: View {
    var body: some View {
        NookDesign.Surface.hairline
            .frame(height: NookDesign.Size.hairlineWidth)
            .padding(.horizontal, 16)
    }
}

private struct MacSheetHeader: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(NookDesign.Font.allo(13, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.leading, 16)
            .padding(.top, NookDesign.Spacing.xs)
            .accessibilityAddTraits(.isHeader)
    }
}

/// One of the page's quick tools: glyph over a short name, a third of the row.
private struct MacToolTile: View {
    let symbol: String
    let title: String
    @Environment(\.nookPrivateSurfaces) private var isPrivate

    var body: some View {
        VStack(spacing: NookDesign.Spacing.sm) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(height: 20)
            Text(title)
                .font(NookDesign.Font.allo(13, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 68)
        .background(NookDesign.Surface.raised(private: isPrivate), in: NookDesign.Radius.shape(macSheetRadius - 4))
        .contentShape(NookDesign.Radius.shape(macSheetRadius - 4))
    }
}

/// A round button: a filled circle a step above the sheet, a bold glyph.
private struct MacSheetCircle: View {
    @Environment(\.nookPrivateSurfaces) private var isPrivate
    let symbol: String
    let label: String
    var size: CGFloat = 28
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.43, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: size, height: size)
                .background(NookDesign.Surface.fillPressed(private: isPrivate), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(MacTilePress(scale: 0.88))
        .help(label)
        .accessibilityLabel(label)
    }
}

/// The phone's press, at the pointer's size: dimmed at once, no shrink (owner, 2026-12-14).
private struct MacTilePress: ButtonStyle {
    var scale: CGFloat = 0.95

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// A whole row that can be pressed: it darkens a touch rather than shrinking.
private struct MacRowPress: ButtonStyle {
    @Environment(\.nookPrivateSurfaces) private var isPrivate
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? NookDesign.Surface.fillPressed(private: isPrivate) : .clear)
    }
}

// MARK: - Tiles

/// Arc's square action tile: a raised dark key with a soft top light, pressing in a touch.
private struct ActionTileStyle: ButtonStyle {
    @Environment(\.nookPrivateSurfaces) private var isPrivate
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isEnabled ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
            .background {
                NookDesign.Radius.shape(NookDesign.Radius.lg)
                    .fill(configuration.isPressed ? NookDesign.Surface.fillPressed(private: isPrivate)
                          : isHovering && isEnabled ? NookDesign.Surface.fillPressed(private: isPrivate) : NookDesign.Surface.fill(private: isPrivate))
                    .overlay(alignment: .top) {
                        // The light catching the key's top edge.
                        NookDesign.Radius.shape(NookDesign.Radius.lg)
                            .strokeBorder(LinearGradient(colors: [.white.opacity(0.12), .clear], startPoint: .top, endPoint: .center))
                    }
            }
            .contentShape(NookDesign.Radius.shape(NookDesign.Radius.lg))
            .animation(NookDesign.Motion.hover(isHovering), value: isHovering)
            .onHoverTracking { isHovering = $0 }
    }
}

private struct ActionTileLabel: View {
    let systemImage: String
    var compact = false

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: compact ? NookDesign.Size.spaceIcon : NookDesign.Size.spaceIcon + 4, weight: .regular))
            .frame(maxWidth: .infinity)
            .frame(height: NookDesign.Size.essentialsTile)
    }
}

// MARK: - Mute Button (reactive to tab state)

private struct MuteButton: View {
    let tab: PageSession?

    var body: some View {
        let muted = tab?.isAudioMuted ?? false
        Button {
            tab?.toggleMute()
        } label: {
            ActionTileLabel(systemImage: muted ? "speaker.slash" : "speaker.wave.2")
        }
        .buttonStyle(ActionTileStyle())
        .help(muted ? "Unmute" : "Mute")
        .disabled(tab == nil)
    }
}

// MARK: - Extension Grid Item

private struct ExtensionGridItem: View {
    let ext: InstalledExtension
    let isPinned: Bool
    let browserManager: BrowserManager
    let windowState: BrowserWindowState
    let settings: NookSettingsService

    @State private var isHovering = false
    @State private var badgeText: String?

    private var currentTab: PageSession? {
        browserManager.tabs.selectedSession(in: windowState)
    }

    var body: some View {
        Button {
            triggerExtensionAction()
        } label: {
            Group {
                if let iconPath = ext.iconPath, let nsImage = NSImage(contentsOfFile: iconPath) {
                    Image(nsImage: nsImage)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: NookDesign.Size.essentialsFavicon + 2, height: NookDesign.Size.essentialsFavicon + 2)
                } else {
                    Image(systemName: "puzzlepiece.extension")
                        .font(NookDesign.Font.title)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: NookDesign.Size.essentialsTile)
            .overlay(alignment: .topTrailing) {
                if let badge = badgeText, !badge.isEmpty {
                    Text(badge)
                        .font(NookDesign.Font.micro)
                        .foregroundStyle(.white)
                        .padding(.horizontal, NookDesign.Spacing.xs)
                        .padding(.vertical, 1)
                        .background(Color.red, in: Capsule())
                        .padding(NookDesign.Spacing.xs)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if isPinned {
                    Image(systemName: "pin.fill")
                        .font(NookDesign.Font.micro)
                        .foregroundStyle(.secondary)
                        .padding(NookDesign.Spacing.xs)
                }
            }
        }
        .buttonStyle(ActionTileStyle())
        .help(ext.name)
        .onHoverTracking { isHovering = $0 }
        .onAppear { refreshBadge() }
        .contextMenu {
            if isPinned {
                Button("Unpin from URL Bar") {
                    settings.pinnedExtensionIDs.removeAll { $0 == ext.id }
                }
            } else {
                Button("Pin to URL Bar") {
                    settings.pinnedExtensionIDs.append(ext.id)
                }
            }
        }
        .accessibilityLabel(ext.name)
        .accessibilityHint("Extension. Double-tap to activate.")
        .accessibilityAddTraits(.isButton)
    }

    private func triggerExtensionAction() {
        guard let ctx = ExtensionSetRegistry.shared.manager(for: windowState).getExtensionContext(for: ext.id) else { return }

        if ctx.webExtension.hasBackgroundContent {
            ctx.loadBackgroundContent { error in
                if let error { Logger(subsystem: "com.nook.browser", category: "ExtensionLibrary").error("Background wake failed: \(error.localizedDescription, privacy: .public)") }
            }
        }

        let adapter = ExtensionSetRegistry.shared.manager(for: windowState).actionAdapter(in: windowState)
        ExtensionSetRegistry.shared.manager(for: windowState).performAction(ctx, for: adapter)
    }

    private func refreshBadge() {
        guard let ctx = ExtensionSetRegistry.shared.manager(for: windowState).getExtensionContext(for: ext.id) else {
            badgeText = nil
            return
        }
        let adapter = ExtensionSetRegistry.shared.manager(for: windowState).actionAdapter(in: windowState)
        badgeText = ctx.action(for: adapter)?.badgeText
    }
}

// MARK: - Site Setting Row

/// Arc's settings row: a round icon, white when the setting is on, a title and its state.
/// Tapping the row flips it; a row with its own controls passes `action: nil`.
private struct SiteSettingRow<Trailing: View>: View {
    @Environment(\.nookPrivateSurfaces) private var isPrivate
    let icon: String
    let title: String
    let subtitle: String
    let isOn: Bool
    let action: (() -> Void)?
    @ViewBuilder let trailing: () -> Trailing

    @State private var isHovering = false
    private let iconSize: CGFloat = 32

    var body: some View {
        HStack(spacing: NookDesign.Spacing.md) {
            Image(systemName: icon)
                .font(.system(size: NookDesign.Size.spaceIcon, weight: .semibold))
                // On reads as a filled key in either appearance: primary fill, glyph knocked out.
                .foregroundStyle(isOn ? AnyShapeStyle(.background) : AnyShapeStyle(.primary))
                .frame(width: iconSize, height: iconSize)
                .background(isOn ? Color.primary : Color.primary.opacity(0.16), in: Circle())
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(NookDesign.Font.label)
                    .lineLimit(1)
                Text(subtitle)
                    .font(NookDesign.Font.secondary)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            trailing()
        }
        .padding(.horizontal, NookDesign.Spacing.xs)
        .padding(.vertical, NookDesign.Spacing.xs)
        .background(isHovering && action != nil ? NookDesign.Surface.fill(private: isPrivate) : .clear, in: NookDesign.Radius.shape(NookDesign.Radius.md))
        .contentShape(NookDesign.Radius.shape(NookDesign.Radius.md))
        .onHoverTracking { isHovering = $0 }
        // On and off at once, glyph and note (owner, 2026-12-14: nothing waits to show).
        .onTapGesture { action?() }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(action == nil ? [] : .isButton)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAction { action?() }
        // Reached with Tab (keyboard navigation on) and turned with Space, as a switch is.
        .focusable(action != nil)
        .onKeyPress(.space) {
            guard let action else { return .ignored }
            action()
            return .handled
        }
    }
}

extension SiteSettingRow where Trailing == EmptyView {
    init(icon: String, title: String, subtitle: String, isOn: Bool, action: @escaping () -> Void) {
        self.init(icon: icon, title: title, subtitle: subtitle, isOn: isOn, action: action) { EmptyView() }
    }
}
