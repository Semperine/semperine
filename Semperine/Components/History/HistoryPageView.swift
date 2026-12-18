// Licensed under GPL-3.0. See LICENSE.
//
//  HistoryPageView.swift
//  Nook
//
//  History as a page over the web content: one column in the phone's manner, search, every visit by day,
//  round checks to delete several at once. Opened with Cmd-Y; selecting a tab closes it.
//

import AppKit
import SwiftUI
import NookDesign
import NookWeb
import NookUI

/// History's two levels. Dark and private: the page frame, with cards one fill up. Light: the grey
/// ground with white cards, as Settings and the phone (owner, 2026-12-13: white on white was faint).
private struct HistoryColors {
    let isPrivate: Bool
    let scheme: ColorScheme
    private var light: Bool { !isPrivate && scheme == .light }
    var page: Color { light ? NookDesign.Surface.ground : NookDesign.Surface.raised(private: isPrivate) }
    var card: Color { light ? NookDesign.Surface.raised : NookDesign.Surface.fill(private: isPrivate) }
    var pressed: Color { light ? NookDesign.Surface.fill : NookDesign.Surface.fillPressed(private: isPrivate) }
    var circle: Color { light ? NookDesign.Surface.raised : NookDesign.Surface.fillPressed(private: isPrivate) }
}

struct HistoryPageView: View {
    @Environment(\.nookPrivateSurfaces) private var isPrivate
    @Environment(\.colorScheme) private var colorScheme
    private var colors: HistoryColors { HistoryColors(isPrivate: isPrivate, scheme: colorScheme) }
    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState

    @State private var query = ""
    @State private var entries: [HistoryEntry] = []
    @State private var hasMore = false
    @State private var isLoading = false
    @State private var selection: Set<UUID> = []
    @State private var loadTask: Task<Void, Never>?
    @FocusState private var searchFocused: Bool

    private let pageSize = 100
    /// One readable column, as the phone's pages (owner, 2026-12-13: the Aave manner).
    private let column: CGFloat = 720
    @State private var confirmingClear = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                header
                    .padding(.bottom, NookDesign.Spacing.xl)
                searchField
                    .padding(.bottom, NookDesign.Spacing.md)
                if entries.isEmpty && !isLoading {
                    Text(query.isEmpty ? "No history yet" : "No results")
                        .font(NookDesign.Tab.font)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, NookDesign.Spacing.xxxl)
                }
                ForEach(Self.days(entries), id: \.day) { group in
                    Text(Self.title(for: group.day))
                        .font(NookDesign.Font.allo(13, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, NookDesign.Spacing.xl)
                        .padding(.top, NookDesign.Spacing.xxl)
                        .padding(.bottom, NookDesign.Spacing.md)
                        .accessibilityAddTraits(.isHeader)
                    VStack(spacing: 0) {
                        ForEach(group.entries) { entry in
                            if entry.id != group.entries.first?.id {
                                NookDesign.Surface.hairline
                                    .frame(height: NookDesign.Size.hairlineWidth)
                                    .padding(.horizontal, NookDesign.Spacing.xl)
                            }
                            HistoryPageRow(
                                entry: entry,
                                isSelected: selection.contains(entry.id),
                                isSelecting: !selection.isEmpty,
                                onToggle: { toggle(entry.id) },
                                onOpen: { open(entry.url, newTab: false) },
                                onOpenInNewTab: { open(entry.url, newTab: true) },
                                onDelete: { delete([entry.id]) })
                        }
                    }
                    .padding(.vertical, NookDesign.Spacing.xs)
                    .background(colors.card, in: NookDesign.Radius.shape(NookDesign.Radius.xl))
                }
                if hasMore {
                    ProgressView()
                        .controlSize(.small)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, NookDesign.Spacing.lg)
                        .id(entries.count)
                        .onAppear(perform: loadMore)
                }
            }
            .frame(maxWidth: column)
            .padding(.horizontal, NookDesign.Spacing.xxxl)
            .padding(.top, NookDesign.Spacing.xxxl)
            .padding(.bottom, NookDesign.Spacing.xxxl)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.automatic)
        .background(colors.page)
        .onAppear {
            searchFocused = true
            reload()
        }
        .onChange(of: query) { _, _ in reload() }
        // Choosing a tab or a space leaves History, as leaving Arc's history tab does.
        .onChange(of: windowState.selectedItemID) { _, _ in close() }
        .onChange(of: windowState.spaceID) { _, _ in close() }
        .onExitCommand(perform: close)
        .confirmationDialog("Clear all history?", isPresented: $confirmingClear) {
            Button("Clear History", role: .destructive) {
                browserManager.historyManager.clearAllHistory()
                browserManager.tabs.clearClosedTabs()
                reload()
            }
        } message: {
            Text("Every visit on this Mac goes, and with sync on, on your other devices too.")
        }
    }

    // MARK: - Header

    /// The title, then what the selection or the page can do, then a close circle.
    private var header: some View {
        HStack(spacing: NookDesign.Spacing.md) {
            Text(selection.isEmpty ? "History" : "\(selection.count) Selected")
                .font(NookDesign.Font.display)
            Spacer(minLength: 0)
            if selection.isEmpty {
                Button("Clear History…") { confirmingClear = true }
                    .buttonStyle(HistoryPillStyle())
                    .disabled(entries.isEmpty)
            } else {
                Button("Cancel") { selection.removeAll() }
                    .buttonStyle(HistoryPillStyle())
                Button("Delete", action: deleteSelected)
                    .buttonStyle(HistoryPillStyle(destructive: true))
            }
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 32, height: 32)
                    .background(colors.circle, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Close History (Escape)")
            .accessibilityLabel("Close History")
        }
    }

    /// The phone's field: a tall rounded capsule. The page is already `raised`, so the field and
    /// the cards are a step up in the ink's fill.
    private var searchField: some View {
        HStack(spacing: NookDesign.Spacing.md) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.secondary)
            TextField("Search history", text: $query)
                .textFieldStyle(.plain)
                .font(NookDesign.Tab.font)
                .focused($searchFocused)
        }
        .padding(.horizontal, NookDesign.Spacing.xl)
        .frame(height: 46)
        .background(colors.card, in: Capsule())
    }

    // MARK: - Data

    private func reload() {
        load(reset: true)
    }

    private func loadMore() {
        guard hasMore, !isLoading else { return }
        load(reset: false)
    }

    private func load(reset: Bool) {
        loadTask?.cancel()
        let text = query
        let offset = reset ? 0 : entries.count
        isLoading = true
        loadTask = Task { @MainActor in
            // No wait after a keystroke (it was 125 ms): the last query's task is cancelled
            // above, so only the newest answer lands (owner, 2026-12-14: instant).
            let history = browserManager.historyManager
            let result = text.isEmpty
                ? await history.getHistory(days: HistoryManager.retentionDays, offset: offset, limit: pageSize)
                : await history.searchHistory(query: text, offset: offset, limit: pageSize)
            guard !Task.isCancelled else { return }
            entries = reset ? result.entries : entries + result.entries
            hasMore = result.hasMore
            isLoading = false
            if reset { selection.removeAll() }
        }
    }

    private func toggle(_ id: UUID) {
        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
    }

    private func deleteSelected() {
        delete(Array(selection))
    }

    /// Rows leave in place, so paging by offset stays lined up with the store.
    private func delete(_ ids: [UUID]) {
        for id in ids { browserManager.historyManager.deleteHistoryEntry(id) }
        // Gone at once, the rows below closing up (owner, 2026-12-14: nothing waits to show).
        entries.removeAll { ids.contains($0.id) }
        selection.subtract(ids)
    }

    private func open(_ url: URL, newTab: Bool) {
        close()
        browserManager.tabs.open(url: url, in: windowState,
                                 placement: newTab || windowState.selectedItemID == nil ? .newTab : .replaceCurrent)
    }

    private func close() {
        withAnimation(NookDesign.Motion.standard) { windowState.isHistoryPageVisible = false }
    }

    // MARK: - Days

    private struct Day {
        let day: Date
        let entries: [HistoryEntry]
    }

    private static func days(_ entries: [HistoryEntry]) -> [Day] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: entries) { calendar.startOfDay(for: $0.lastVisited) }
        return grouped.keys.sorted(by: >).map { day in
            Day(day: day, entries: grouped[day]!.sorted { $0.lastVisited > $1.lastVisited })
        }
    }

    private static func title(for day: Date) -> String {
        let full = day.formatted(.dateTime.weekday(.wide).day().month(.wide).year())
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        return full
    }
}

private struct HistoryPageRow: View {
    @Environment(\.nookPrivateSurfaces) private var isPrivate
    @EnvironmentObject private var browserManager: BrowserManager
    let entry: HistoryEntry
    let isSelected: Bool
    /// While anything is selected the circles stay out, and a click selects.
    let isSelecting: Bool
    let onToggle: () -> Void
    let onOpen: () -> Void
    let onOpenInNewTab: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false
    /// The check and the menu each show only while the pointer is on their own spot, not
    /// anywhere on the row, and at once (owner, 2026-12-14), as a tab's close button.
    @State private var isCheckHovered = false
    @State private var isMenuHovered = false

    private func instantly(_ change: () -> Void) {
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant, change)
    }

    var body: some View {
        HStack(spacing: NookDesign.Spacing.md) {
            // A round check, as the phone's lists select: shown on its spot or while selecting.
            Button(action: onToggle) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(isSelected ? AnyShapeStyle(NookDesign.Surface.accent) : AnyShapeStyle(.tertiary))
                    // The row's full height at its left end, in its corners, as a tab's close
                    // button (owner, 2026-12-14), lit with the quiet fill under the pointer.
                    .frame(width: 56, height: 56)
                    .background(isCheckHovered ? NookDesign.Surface.fillPressed(private: isPrivate) : Color.clear,
                                in: NookDesign.Radius.shape(NookDesign.Radius.lg))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.leading, -NookDesign.Spacing.md)
            .opacity(isCheckHovered || isSelecting ? 1 : 0)
            .onHoverTracking { hovering in instantly { isCheckHovered = hovering } }
            .accessibilityLabel(isSelected ? "Deselect \(entry.displayTitle)" : "Select \(entry.displayTitle)")
            HistoryFavicon(url: entry.url)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.displayTitle)
                    .font(NookDesign.Tab.font)
                    .lineLimit(1)
                Text(Self.host(entry.url))
                    .font(NookDesign.Font.caption)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: NookDesign.Spacing.md)
            ZStack(alignment: .trailing) {
                Text(entry.lastVisited.formatted(date: .omitted, time: .shortened))
                    .font(NookDesign.Font.allo(13, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .opacity(isMenuHovered ? 0 : 1)
                Menu {
                    Button("Open in New Tab", action: onOpenInNewTab)
                    Button("Copy Link") {
                        NSPasteboard.general.clearContents()
                        // Cleaned of trackers, as every Copy Link is.
                        NSPasteboard.general.setString(
                            browserManager.contentBlockerManager.cleanedForSharing(entry.url).absoluteString, forType: .string)
                    }
                    Divider()
                    Button("Remove from History", action: onDelete)
                } label: {
                    Image(systemName: "ellipsis")
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                // The row's full height at its right end, in its corners, as a tab's close
                // button (owner, 2026-12-14).
                .buttonStyle(NookIconButtonStyle(size: 56, radius: NookDesign.Radius.lg))
                .opacity(isMenuHovered ? 1 : 0)
                .contentShape(Rectangle())
                .padding(.trailing, -NookDesign.Spacing.md)
                .accessibilityHidden(true)
                .onHoverTracking { hovering in instantly { isMenuHovered = hovering } }
            }
        }
        .padding(.horizontal, NookDesign.Spacing.md)
        .frame(height: 56)
        .background(isHovered || isSelected ? NookDesign.Surface.fill(private: isPrivate) : .clear, in: NookDesign.Radius.shape(NookDesign.Radius.lg))
        .contentShape(NookDesign.Radius.shape(NookDesign.Radius.lg))
        .padding(.horizontal, NookDesign.Spacing.xs)
        .onHoverTracking { hovering in
            instantly {
                isHovered = hovering
                if !hovering { isCheckHovered = false; isMenuHovered = false }
            }
        }
        .onTapGesture { isSelecting ? onToggle() : onOpen() }
        // The row opens from VoiceOver and the keyboard as it does from a click.
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, onOpen)
        .accessibilityAction(named: "Open in New Tab", onOpenInNewTab)
        .accessibilityAction(named: isSelected ? "Deselect" : "Select", onToggle)
        .accessibilityAction(named: "Remove from History", onDelete)
        .contextMenu {
            Button("Open", action: onOpen)
            Button("Open in New Tab", action: onOpenInNewTab)
            Button(isSelected ? "Deselect" : "Select", action: onToggle)
            Divider()
            Button("Remove from History", action: onDelete)
        }
    }

    private static func host(_ url: URL) -> String {
        let host = url.host() ?? url.absoluteString
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

/// A soft pill, as Settings' buttons; red when it deletes.
private struct HistoryPillStyle: ButtonStyle {
    @Environment(\.nookPrivateSurfaces) private var isPrivate
    @Environment(\.colorScheme) private var colorScheme
    var destructive = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(NookDesign.Font.allo(13, weight: .semibold))
            .foregroundStyle(destructive ? AnyShapeStyle(NookDesign.Surface.danger) : AnyShapeStyle(.primary))
            .padding(.horizontal, 14)
            .frame(height: 32)
            .background({
                let colors = HistoryColors(isPrivate: isPrivate, scheme: colorScheme)
                return configuration.isPressed ? colors.pressed : colors.card
            }(), in: Capsule())
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.45)
    }
}
