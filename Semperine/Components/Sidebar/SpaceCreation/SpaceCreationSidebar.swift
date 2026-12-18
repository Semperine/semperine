// Licensed under GPL-3.0. See LICENSE.
//
//  SpaceCreationSidebar.swift
//  Nook
//
//  Create a Space, in the sidebar: name and profile. Open while
//  `BrowserWindowState.spaceDraftTheme` is set; spaces have no colours of their own
//  (owner, 2026-12-12), so the draft theme is only the flag.
//

import SwiftUI
import NookDesign
import NookSettings
import NookTabsCore
import NookWeb
import NookUI

struct SpaceCreationSidebar: View {
    @Environment(TabsController.self) private var tabs
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.nookSettings) private var settings
    @Environment(\.tabActions) private var actions

    @State private var name = ""
    @State private var icon = ""
    @State private var showIconPicker = false
    /// The space whose logins the new one shares; nil is a new profile.
    @State private var loginsFrom: UUID?
    /// For a new profile: the extension set it syncs with; nil is Separate.
    @State private var extensionsFrom: UUID?
    @FocusState private var nameFocused: Bool

    private let cardSize = CGSize(width: 44, height: 56)

    var body: some View {
        VStack(spacing: NookDesign.Spacing.lg) {
            header
                .padding(.top, NookDesign.Spacing.xxxl)
                .padding(.bottom, NookDesign.Spacing.md)

            nameField
            profileRow
            if loginsFrom == nil, tabs.profiles.count > 0 { extensionsRow }

            Spacer(minLength: 0)

            VStack(spacing: NookDesign.Spacing.sm) {
                Button(action: create) {
                    Text("Create Space")
                        .font(NookDesign.Font.body)
                        .frame(maxWidth: .infinity)
                        .frame(height: NookDesign.Size.row + NookDesign.Spacing.xs)
                }
                .buttonStyle(CreateButtonStyle(fill: NookDesign.Surface.accent, darkText: false))
                .keyboardShortcut(.defaultAction)

                Button("Cancel", action: cancel)
                    .buttonStyle(.plain)
                    .font(NookDesign.Font.body)
                    .foregroundStyle(.secondary)
                    .frame(height: NookDesign.Size.row)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(.horizontal, NookDesign.Spacing.sidebarInset)
        .padding(.bottom, NookDesign.Spacing.lg)
        .onAppear {
            loginsFrom = windowState.spaceID.flatMap { tabs.space($0) }.flatMap { $0.isAgent ? nil : $0.id }
            extensionsFrom = ExtensionSetRegistry.shared.setID(for: windowState)
            nameFocused = true
        }
        .onExitCommand(perform: cancel)
    }

    // MARK: - Header

    /// Three cards fanned out, the way spaces stack in the switcher.
    private var header: some View {
        VStack(spacing: NookDesign.Spacing.md) {
            ZStack {
                ForEach(0..<3, id: \.self) { index in
                    NookDesign.Radius.shape(NookDesign.Radius.md)
                        .fill(index == 1 ? NookDesign.Surface.raised : NookDesign.Surface.sheet)
                        .overlay(NookDesign.Radius.shape(NookDesign.Radius.md).strokeBorder(NookDesign.Surface.hairline))
                        .frame(width: cardSize.width, height: cardSize.height)
                        .rotationEffect(.degrees(Double(index - 1) * 12))
                        .offset(x: CGFloat(index - 1) * NookDesign.Spacing.xl, y: index == 1 ? -NookDesign.Spacing.xs : 0)
                        .zIndex(index == 1 ? 1 : 0)
                        .nookElevation(.raised)
                }
            }
            .frame(height: cardSize.height + NookDesign.Spacing.lg)

            Text("Create a Space")
                .font(NookDesign.Font.titleLarge)
            Text("Organize your tabs into a new space")
                .font(NookDesign.Font.bodyRegular)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    // MARK: - Fields

    private var nameField: some View {
        HStack(spacing: NookDesign.Spacing.sm) {
            Button { showIconPicker = true } label: {
                SpaceIcon(icon)
                    .foregroundStyle(.secondary)
                    .frame(width: NookDesign.Size.iconButton, height: NookDesign.Size.iconButton)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Space icon")
            .popover(isPresented: $showIconPicker) {
                SpaceIconPicker(icon: $icon, onSelect: { showIconPicker = false })
            }
            TextField("Space name…", text: $name)
                .textFieldStyle(.plain)
                .focused($nameFocused)
                .onSubmit(create)
        }
        .font(NookDesign.Font.body)
        .padding(.horizontal, NookDesign.Spacing.rowPadding)
        .frame(height: NookDesign.Size.row + NookDesign.Spacing.xs)
        .nookControlSurface(in: NookDesign.Radius.shape(NookDesign.Radius.md))
    }

    private var profileRow: some View {
        HStack(spacing: NookDesign.Spacing.sm) {
            Image(systemName: "person.2")
                .foregroundStyle(.secondary)
            Text("Profile")
            Spacer(minLength: 0)
            Menu {
                ForEach(tabs.profiles) { profile in
                    Button(profile.name) { loginsFrom = profile.spaceIDs.first }
                }
                Divider()
                Button("New Profile") { loginsFrom = nil }
            } label: {
                Text(profileName)
            }
            .menuStyle(.button)
            .buttonStyle(RectNavButtonStyle())
            .fixedSize()
        }
        .font(NookDesign.Font.body)
        .padding(.horizontal, NookDesign.Spacing.rowPadding)
        .frame(height: NookDesign.Size.row + NookDesign.Spacing.xs)
        .nookControlSurface(in: NookDesign.Radius.shape(NookDesign.Radius.md))
    }

    private var extensionOptions: [ExtensionSetOption] {
        ExtensionSetOptions.options(for: nil, profiles: tabs.profiles, sets: settings.extensionSets,
                                    defaultSet: ExtensionSetRegistry.shared.defaultSetID)
    }

    private var extensionsRow: some View {
        HStack(spacing: NookDesign.Spacing.sm) {
            Image(systemName: "puzzlepiece.extension")
                .foregroundStyle(.secondary)
            Text("Extensions")
            Spacer(minLength: 0)
            Menu {
                ForEach(extensionOptions) { option in
                    Button(option.label) { extensionsFrom = option.set }
                }
            } label: {
                Text(extensionOptions.first { $0.set == extensionsFrom }?.label ?? "Separate")
            }
            .menuStyle(.button)
            .buttonStyle(RectNavButtonStyle())
            .fixedSize()
        }
        .font(NookDesign.Font.body)
        .padding(.horizontal, NookDesign.Spacing.rowPadding)
        .frame(height: NookDesign.Size.row + NookDesign.Spacing.xs)
        .nookControlSurface(in: NookDesign.Radius.shape(NookDesign.Radius.md))
    }

    private var profileName: String {
        guard let loginsFrom else { return "New Profile" }
        return tabs.profiles.first { $0.spaceIDs.contains(loginsFrom) }?.name ?? "New Profile"
    }

    // MARK: - Actions

    private func create() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let spaceID = tabs.createSpace(
            name: trimmed.isEmpty ? "New Space" : trimmed,
            icon: icon,
            accentHex: SpaceRecord.neutralAccentHex,
            after: tabs.orderedSpaces.last { !$0.isAgent }?.id,
            sharingLoginsWith: loginsFrom
        ) else { return }
        if loginsFrom == nil, let profile = tabs.tree.dataStoreID(for: spaceID),
           extensionsFrom != ExtensionSetRegistry.shared.defaultSetID {
            actions?.setExtensionSet(ofProfile: profile, to: extensionsFrom)
        }
        windowState.spaceDraftTheme = nil
        tabs.setSpace(spaceID, in: windowState)
    }

    private func cancel() {
        windowState.spaceDraftTheme = nil
    }
}

private struct CreateButtonStyle: ButtonStyle {
    let fill: Color
    let darkText: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(darkText ? Color.black : Color.white)
            .background(fill.opacity(configuration.isPressed ? 0.85 : 1), in: NookDesign.Radius.shape(NookDesign.Radius.md))
    }
}
