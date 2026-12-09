// Licensed under GPL-3.0. See LICENSE.
//
//  OtherDevicesRows.swift
//  NookiOS
//
//  Tabs open on the person's other devices, under the phone's own rows in the
//  tab sheet. The Mac shows the same list in its sidebar menu's Devices tab.
//  Nothing appears until iCloud sync is on and another device has published.
//

import SwiftUI
import NookDesign
import NookSync
import NookUI
import NookWeb

struct OtherDevicesRows: View {
    /// Closes the sheet once a tab has been opened.
    let onOpen: () -> Void

    @Environment(TabsController.self) private var tabs
    @Environment(BrowserWindowState.self) private var window

    /// Devices whose tabs are showing. Each starts folded to its name.
    @State private var open: Set<UUID> = []

    /// The other devices that have tabs open. The sheet also asks, to size the gap above this list.
    @MainActor
    static func devices(in tabs: TabsController) -> [DeviceTabsPayload] {
        #if DEBUG
        // Hands-off look check: `-NookSampleDevices YES` lists made-up devices without iCloud.
        if UserDefaults.standard.bool(forKey: "NookSampleDevices") { return samples }
        #endif
        return (tabs.syncEngine?.otherDevices ?? []).filter { !$0.tabs.isEmpty }
    }

    var body: some View {
        let devices = Self.devices(in: tabs)
        if !devices.isEmpty {
            VStack(alignment: .leading, spacing: NookDesign.Spacing.rowGap) {
                Divider()
                    .padding(.top, NookDesign.Spacing.md)
                    .padding(.bottom, NookDesign.Spacing.xl)
                ForEach(devices, id: \.deviceID) { device in
                    // One stack per device: rows keyed by position alone would share ids
                    // across devices in the outer stack, and the second device's would not draw.
                    VStack(alignment: .leading, spacing: NookDesign.Spacing.rowGap) {
                        Button {
                            open.formSymmetricDifference([device.deviceID])
                        } label: {
                            header(device, isOpen: open.contains(device.deviceID))
                        }
                        .buttonStyle(BouncyPress(scale: 0.97))
                        Fold(isOpen: open.contains(device.deviceID)) {
                            Color.clear.frame(height: NookDesign.Spacing.md)
                            ForEach(Array(device.tabs.enumerated()), id: \.offset) { _, tab in
                                row(tab)
                            }
                        }
                    }
                }
            }
        }
    }

    private func header(_ device: DeviceTabsPayload, isOpen: Bool) -> some View {
        HStack(spacing: NookDesign.Spacing.md) {
            Glyph(DeviceTabs.symbolName(forDeviceNamed: device.name), size: NookDesign.Size.favicon - 6)
                .foregroundStyle(.secondary)
                .frame(width: NookDesign.Size.favicon)
            Text(device.name)
                .font(NookDesign.Font.body.weight(.semibold))
                .lineLimit(1)
            Spacer(minLength: NookDesign.Spacing.md)
            Text("\(device.tabs.count)")
                .font(NookDesign.Font.secondary)
                .foregroundStyle(.tertiary)
                .monospacedDigit()
            Glyph("chevron.down", size: NookDesign.Size.rowGlyph - 3)
                .foregroundStyle(.tertiary)
                .rotationEffect(.degrees(isOpen ? 180 : 0))
                .animation(NookDesign.Motion.bouncy, value: isOpen)
        }
        .padding(.horizontal, NookDesign.Spacing.rowPadding)
        .frame(height: NookDesign.Tab.height)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func row(_ tab: DeviceTabsPayload.Tab) -> some View {
        let host = tab.url.host() ?? tab.url.absoluteString
        return Button {
            tabs.open(url: tab.url, in: window, placement: .newTab)
            onOpen()
        } label: {
            HStack(spacing: NookDesign.Spacing.md) {
                Glyph("globe", size: NookDesign.Size.favicon - 4)
                    .foregroundStyle(.secondary)
                    .frame(width: NookDesign.Size.favicon)
                VStack(alignment: .leading, spacing: 0) {
                    Text(tab.title.isEmpty ? host : tab.title)
                        .font(NookDesign.Font.body)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    // An untitled tab already shows its host as the title.
                    if !tab.title.isEmpty {
                        Text(host)
                            .font(NookDesign.Font.secondary)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, NookDesign.Spacing.rowPadding)
            .frame(height: NookDesign.Tab.height + NookDesign.Spacing.xs)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    #if DEBUG
    private static let samples: [DeviceTabsPayload] = [
        DeviceTabsPayload(
            deviceID: UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!,
            name: "Sample MacBook Pro", lastSeen: Date().addingTimeInterval(-300),
            tabs: [
                .init(url: URL(string: "https://example.com/")!, title: "Example Domain", spaceID: UUID()),
                .init(url: URL(string: "https://www.wikipedia.org/")!, title: "Wikipedia", spaceID: UUID()),
                .init(url: URL(string: "https://developer.apple.com/documentation/")!, title: "", spaceID: UUID()),
            ]),
        DeviceTabsPayload(
            deviceID: UUID(uuidString: "00000000-0000-0000-0000-0000000000A2")!,
            name: "Sample iPad", lastSeen: Date().addingTimeInterval(-90_000),
            tabs: [.init(url: URL(string: "https://www.apple.com/")!, title: "Apple", spaceID: UUID())]),
    ]
    #endif
}
