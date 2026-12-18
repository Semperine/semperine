// Licensed under GPL-3.0. See LICENSE.
//
//  HistorySection.swift
//  Semperine
//
//  History at the sidebar's foot, under Bookmarks (owner, 2026-12-15: "add history to the mac
//  sidebar too", after the phone's History page): the latest visits as tab rows, five then a
//  scroll. A click opens one in the tab in front, ⌘-click in a new tab; the header's clock
//  opens the whole History page (⌘Y), and a row's X takes it out of history.
//

import AppKit
import NookDesign
import NookUI
import NookWeb
import SwiftUI

struct HistorySection: View {
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState

    @State private var entries: [HistoryEntry] = []
    @State private var hovered: UUID?
    /// The row whose Remove the pointer is on; the button shows only then (owner, 2026-12-14).
    @State private var buttonHovered: UUID?

    /// Rows shown before the list scrolls inside the section, and how many it holds.
    private static let visibleRows = 5
    private static let limit = 30
    private static var rowHeight: CGFloat { NookDesign.Tab.height }

    private var history: HistoryManager { browserManager.historyManager }

    var body: some View {
        let isOpen = windowState.isHistoryVisible
        SidebarFootSection(title: "History", count: entries.count, isOpen: isOpen, toggle: {
            windowState.isHistoryVisible.toggle()
        }, actions: [
            ("Show All History", { browserManager.showHistory() }),
        ]) {
            SidebarHeaderButton(symbol: "clock", label: "Show All History (⌘Y)") {
                browserManager.showHistory()
            }
        } content: {
            if entries.isEmpty {
                Text("Pages you visit show here.")
                    .font(NookDesign.Font.allo(13, weight: .medium))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, NookDesign.Spacing.rowPadding)
                    .padding(.vertical, NookDesign.Spacing.sm)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                // Plain rows, not a List, so they sit flush with the tabs, as Bookmarks' do.
                ScrollView(.vertical) {
                    VStack(spacing: 0) {
                        ForEach(entries) { entry in
                            row(entry)
                                .padding(.vertical, NookDesign.Tab.verticalInset)
                        }
                    }
                }
                .scrollIndicators(.never)
                .frame(height: CGFloat(min(entries.count, Self.visibleRows)) * NookDesign.Tab.stride)
            }
        }
        // Read again whenever a visit, a removal or a clear lands, and only while unfolded.
        .task(id: isOpen ? history.revision : -1) {
            guard isOpen else { return }
            let result = await history.getHistory(days: HistoryManager.retentionDays, offset: 0, limit: Self.limit)
            guard !Task.isCancelled else { return }
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { entries = result.entries }
        }
    }

    private func row(_ entry: HistoryEntry) -> some View {
        HStack(spacing: NookDesign.Spacing.md) {
            HistoryFavicon(url: entry.url)
                .clipShape(NookDesign.Radius.shape(NookDesign.Radius.xs))
            Text(entry.displayTitle)
                .font(NookDesign.Tab.font)
                .lineLimit(1)
                .opacity(hovered == entry.id ? 1 : NookDesign.Tab.restingTitleOpacity)
            Spacer(minLength: 0)
            removeButton(entry)
        }
        .padding(.leading, NookDesign.Spacing.rowPadding)
        .frame(height: Self.rowHeight)
        .contentShape(Rectangle())
        .nookTabSurface(selected: false, hovered: hovered == entry.id)
        .onHover { hovered = $0 ? entry.id : (hovered == entry.id ? nil : hovered) }
        .onTapGesture { open(entry.url, newTab: NSEvent.modifierFlags.contains(.command)) }
        .help(entry.url.absoluteString)
        .contextMenu {
            Button("Open in New Tab") { open(entry.url, newTab: true) }
            Button("Copy Link") { copy(entry.url) }
            Divider()
            Button("Remove from History") { remove(entry) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open(entry.url, newTab: false) }
        .accessibilityAction(named: "Open in New Tab") { open(entry.url, newTab: true) }
        .accessibilityAction(named: "Remove from History") { remove(entry) }
    }

    /// A square the row's full height at its right end, drawn only while the pointer is on it,
    /// as a tab's close button.
    private func removeButton(_ entry: HistoryEntry) -> some View {
        Button { remove(entry) } label: {
            Image(systemName: "xmark")
        }
        .buttonStyle(NookIconButtonStyle(size: Self.rowHeight, radius: NookDesign.Tab.radius))
        .help("Remove from History")
        .opacity(buttonHovered == entry.id ? 1 : 0)
        .contentShape(Rectangle())
        .accessibilityHidden(true)
        .onHover { hovering in
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) {
                buttonHovered = hovering ? entry.id : (buttonHovered == entry.id ? nil : buttonHovered)
            }
        }
    }

    /// In the tab in front, as the History page opens a visit; a new tab when there is none.
    private func open(_ url: URL, newTab: Bool) {
        browserManager.tabs.open(url: url, in: windowState,
                                 placement: newTab || windowState.selectedItemID == nil ? .newTab : .replaceCurrent)
    }

    private func copy(_ url: URL) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        // Cleaned of trackers, as every Copy Link is.
        pasteboard.setString(browserManager.contentBlockerManager.cleanedForSharing(url).absoluteString, forType: .string)
    }

    /// Gone at once, the rows below closing up.
    private func remove(_ entry: HistoryEntry) {
        history.deleteHistoryEntry(entry.id)
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { entries.removeAll { $0.id == entry.id } }
    }
}
