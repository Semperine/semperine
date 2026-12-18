// Licensed under GPL-3.0. See LICENSE.
//
//  HistoryPage.swift
//  NookiOS
//
//  The pages visited, newest first, by day: a page of the one sheet, reached from This
//  Page's header (owner, 2026-12-15). A tap opens a visit in the tab in front, a hold offers
//  a new tab, a clean link and Delete, and a swipe from the right edge deletes it. Private
//  tabs keep no history, so nothing of theirs is here.
//

import SwiftUI
import NookDesign
import NookWeb

struct HistoryPage: View {
    let onBack: () -> Void

    @EnvironmentObject private var model: BrowserModel
    @Environment(TabsController.self) private var tabs

    @State private var query = ""
    @State private var entries: [HistoryEntry] = []
    @State private var hasMore = false
    @State private var loaded = false
    @State private var showingClear = false

    private static let page = 100

    /// The visits by day, newest day first, each day's newest first.
    private var days: [(day: Date, entries: [HistoryEntry])] {
        let calendar = Calendar.current
        var out: [(day: Date, entries: [HistoryEntry])] = []
        for entry in entries {
            let day = calendar.startOfDay(for: entry.lastVisited)
            if out.last?.day == day { out[out.count - 1].entries.append(entry) } else { out.append((day, [entry])) }
        }
        return out
    }

    var body: some View {
        VStack(spacing: NookDesign.Spacing.lg) {
            HStack(spacing: NookDesign.Spacing.lg) {
                SheetCircle(symbol: "chevron.left", label: "Back", action: onBack)
                Text("History")
                    .font(NookDesign.Font.titleLarge)
                Spacer(minLength: 0)
                SheetCircle(symbol: "trash", label: "Clear History") { showingClear = true }
                    .disabled(entries.isEmpty && query.isEmpty)
                SheetCircle(symbol: "xmark", label: "Close") { model.sheet = nil }
            }
            .padding(.horizontal, NookDesign.Spacing.xxl)
            searchField
                .padding(.horizontal, NookDesign.Spacing.xxl)
            if loaded && entries.isEmpty {
                Text(query.isEmpty ? "No history yet." : "No pages match.")
                    .font(NookDesign.Font.bodyRegular)
                    .foregroundStyle(.secondary)
                    .padding(.top, NookDesign.Spacing.xxxl)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else {
                list
            }
        }
        .padding(.top, NookDesign.Spacing.xxl + NookDesign.Spacing.md)
        .task(id: query) {
            // A pause between keystrokes before the store is asked; the first load is at once.
            if loaded { try? await Task.sleep(for: .milliseconds(120)) }
            guard !Task.isCancelled else { return }
            await load(reset: true)
        }
        .confirmationDialog("Clear all browsing history on this iPhone?", isPresented: $showingClear) {
            Button("Clear History", role: .destructive) { clearAll() }
        }
    }

    private var searchField: some View {
        HStack(spacing: NookDesign.Spacing.md) {
            Glyph("magnifyingglass", size: NookDesign.Size.rowGlyph)
                .foregroundStyle(.secondary)
            TextField("Search History", text: $query)
                .font(NookDesign.Font.bodyRegular)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Glyph("xmark.circle.fill", size: NookDesign.Size.rowGlyph)
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear Search")
            }
        }
        .padding(.horizontal, NookDesign.Spacing.lg)
        .frame(height: 46)
        .background(NookDesign.Surface.raised, in: Capsule())
    }

    private var list: some View {
        List {
            ForEach(days, id: \.day) { day in
                Text(Self.dayTitle(day.day))
                    .font(NookDesign.Font.bodyRegular.weight(.medium))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                    .listRowInsets(EdgeInsets(top: NookDesign.Spacing.md, leading: NookDesign.Spacing.xxl, bottom: 0, trailing: NookDesign.Spacing.xxl))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                ForEach(day.entries) { entry in
                    row(entry)
                        .listRowInsets(EdgeInsets(top: 0, leading: NookDesign.Spacing.rowPadding, bottom: 0, trailing: NookDesign.Spacing.rowPadding))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button { delete(entry) } label: { Label("Delete", systemImage: "trash") }
                                .tint(Color.gray)
                        }
                        .onAppear { if entry.id == entries.last?.id, hasMore { Task { await load(reset: false) } } }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.immediately)
    }

    private func row(_ entry: HistoryEntry) -> some View {
        Button {
            model.navigate(entry.url.absoluteString)
            model.sheet = nil
        } label: {
            HStack(spacing: NookDesign.Spacing.lg) {
                SiteIcon(url: entry.url, fallback: "globe")
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.displayTitle)
                        .font(NookDesign.Tab.font)
                        .lineLimit(1)
                    Text(Self.host(entry.url))
                        .font(NookDesign.Font.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: NookDesign.Spacing.sm)
                Text(entry.lastVisited, format: .dateTime.hour().minute())
                    .font(NookDesign.Font.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .padding(.horizontal, NookDesign.Spacing.md)
            .frame(height: 60)
            .contentShape(Rectangle())
        }
        .buttonStyle(BouncyPress(scale: 0.97))
        .contextMenu {
            Button("Open in New Tab", systemImage: "plus.square.on.square") {
                model.openInNewTab(entry.url.absoluteString)
                model.sheet = nil
            }
            Button("Copy Link", systemImage: "link") {
                UIPasteboard.general.setURL(model.blocker.cleanedForSharing(entry.url), localOnly: false)
                model.flash("Link copied.")
            }
            Button("Delete", systemImage: "trash", role: .destructive) { delete(entry) }
        } preview: {
            Text(entry.url.absoluteString)
                .font(NookDesign.Font.caption)
                .padding()
        }
    }

    // MARK: - Loading

    private func load(reset: Bool) async {
        guard let history = tabs.history else { return loaded = true }
        let offset = reset ? 0 : entries.count
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let result = words.isEmpty
            ? await history.getHistory(days: 3650, offset: offset, limit: Self.page)
            : await history.searchHistory(query: words, offset: offset, limit: Self.page)
        guard !Task.isCancelled else { return }
        var instant = Transaction(); instant.disablesAnimations = true
        withTransaction(instant) {
            entries = reset ? result.entries : entries + result.entries
            hasMore = result.hasMore
            loaded = true
        }
    }

    private func delete(_ entry: HistoryEntry) {
        tabs.history?.deleteHistoryEntry(entry.id)
        entries.removeAll { $0.id == entry.id }
    }

    private func clearAll() {
        // As Settings' Clear History.
        tabs.history?.clearAllHistory()
        tabs.clearClosedTabs()
        RecentSearches.shared.clear()
        model.flash("History cleared.")
        entries = []
        hasMore = false
    }

    // MARK: - Words

    private static func host(_ url: URL) -> String {
        guard let host = url.host() else { return url.absoluteString }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    private static func dayTitle(_ day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        let sameYear = calendar.isDate(day, equalTo: Date(), toGranularity: .year)
        return day.formatted(sameYear ? .dateTime.weekday(.wide).month(.wide).day()
                                      : .dateTime.month(.wide).day().year())
    }
}
