// Licensed under GPL-3.0. See LICENSE.
//
//  SpaceTab.swift
//  Nook
//
//  Created by Maciek Bagiński on 30/07/2025.
//

import SwiftUI
#if os(macOS)
import AppKit
#endif
import NookDesign
import NookTabsCore
import NookWeb

/// One tab row in the sidebar outline.
public struct SpaceTab: View {
    @Environment(\.nookPrivateSurfaces) private var isPrivate
    let item: Item
    var menuContext: TabMenuContext = .sidebar
    /// A tab with a trail of child tabs draws a chevron that collapses it, as a folder row does.
    var hasChildren = false

    @State private var isHovering: Bool = false
    @State private var isCloseHovering: Bool = false
    @State private var isResetHovering: Bool = false
    @State private var draftName: String = ""
    @State private var selectedOnPress = false
    @FocusState private var isTextFieldFocused: Bool
    @Environment(BrowserWindowState.self) private var windowState
    @Environment(\.tabActions) private var actions
    @Environment(\.nookSettings) private var nookSettings
    private let renameState = SidebarRenameState.shared

    @Environment(TabsController.self) private var tabs
    @Environment(\.heldTabSelection) private var heldSelection
    @Environment(\.tabRowWillSelect) private var willSelect
    private var session: PageSession? { tabs.session(for: item.id) }
    private var isRenaming: Bool { renameState.itemID == item.id }

    /// The close button shows only while the pointer is on its spot, not anywhere on the row
    /// (owner, 2026-12-14). On the Mac the spot is always there to be found; elsewhere (an iPad
    /// pointer) it comes with the row's hover, so the phone's rows keep their whole width for taps.
    private var closeZoneActive: Bool {
        #if os(macOS)
        !isRenaming
        #else
        isHovering
        #endif
    }
    private var showsClose: Bool { isCloseHovering }
    private var isUnloaded: Bool { session?.isUnloaded ?? true }


    public init(
        item: Item,
        menuContext: TabMenuContext = .sidebar,
        hasChildren: Bool = false
    ) {
        self.item = item
        self.menuContext = menuContext
        self.hasChildren = hasChildren
    }

    /// The folder row's chevron; clicking it collapses the trail without selecting the tab.
    private var trailChevron: some View {
        let isOpen = tabs.isOpen(folder: item.id)
        return Button(action: {
            var instant = Transaction(); instant.disablesAnimations = true
            withTransaction(instant) { tabs.toggleFolder(item.id) }
        }) {
            Image(systemName: "chevron.right")
                .font(.system(size: NookDesign.Size.rowGlyph - 1, weight: .semibold))
                .foregroundStyle(.tertiary)
                .rotationEffect(.degrees(isOpen ? 90 : 0))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    public var body: some View {
        let title = tabs.title(for: item)
        Button(action: {
            let current = tabs.selectedItemID(in: windowState)
            if clickHolds(.command) {
                windowState.multiSelection.toggle(item.id, current: current)
                return
            }
            if clickHolds(.shift) {
                windowState.multiSelection.extend(to: item.id, rows: tabs.sectionTabIDs(containing: item.id, in: windowState), current: current)
                return
            }
            windowState.multiSelection.clear()
            if selectedOnPress {
                selectedOnPress = false
            } else if isCurrentTab {
                // A click on the current tab renamed it far too easily (owner, 2026-12-15): on
                // the Mac it takes a triple click, or the menu's Rename; on the phone, the hold
                // menu's Rename, and a tap just goes to the tab.
                #if os(macOS)
                if (NSApp.currentEvent?.clickCount ?? 0) >= 3 { startRename(title) }
                #else
                willSelect?()
                tabs.select(item.id, in: windowState)
                #endif
            } else {
                if isRenaming { commitRename() }
                willSelect?()
                tabs.select(item.id, in: windowState)
            }
        }) {
            HStack(spacing: NookDesign.Spacing.md) {
                if hasChildren { trailChevron }
                ItemFavicon(item: item, session: session)
                    .frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
                    .clipShape(NookDesign.Radius.shape(NookDesign.Radius.xs))
                    .opacity(isUnloaded ? NookDesign.Surface.unloadedOpacity : 1)
                if let session, session.hasAudioContent || session.hasPlayingAudio || session.isAudioMuted {
                    Button(action: { session.toggleMute() }) {
                        Image(systemName: session.isAudioMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.system(size: NookDesign.Size.rowGlyph, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(session.isAudioMuted ? "Unmute" : "Mute")
                }

                if isRenaming {
                    TextField("", text: $draftName)
                        .accessibilityLabel("Tab Name")
                        .font(NookDesign.Tab.font)
                        .foregroundStyle(.primary)
                        .opacity(isUnloaded ? NookDesign.Surface.unloadedOpacity : 1)
                        .textFieldStyle(.plain)
                        .onSubmit { commitRename() }
                        .onEscapeKey { renameState.itemID = nil }
                        .focused($isTextFieldFocused)
                        .onAppear {
                            if draftName.isEmpty { draftName = title }
                            isTextFieldFocused = true
                        }
                } else {
                    // Hidden shrinkable copy sizes the row; the visible copy is laid out at
                    // full width and faded, so long titles never widen the row.
                    Text(title)
                        .font(NookDesign.Tab.font)
                        .lineLimit(1)
                        .hidden()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(alignment: .leading) {
                            label(title)
                                .font(NookDesign.Tab.font)
                                .foregroundStyle(.primary)
                                #if os(macOS)
                                .opacity(showsAsCurrent || isHovering ? 1 : NookDesign.Tab.restingTitleOpacity)
                                #endif
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .id(title)
                        }
                        // A rename, like a page changing its own title, swaps without motion.
                        // The text ends before the close button while it shows.
                        .nookTrailingFade(reserving: showsClose ? NookDesign.Tab.height - NookDesign.Spacing.rowPadding + NookDesign.Spacing.xs + (showsReset && isHovering ? NookDesign.Tab.height : 0) : 0)
                        .textSelection(.disabled)
                        .opacity(isUnloaded ? NookDesign.Surface.unloadedOpacity : 1)
                }
                #if os(macOS)
                // A tab on a bookmarked page carries a filled bookmark in the accent at its right
                // end (owner, 2026-12-19: "the tab that appears in the regular tabs list has like
                // a bookmark icon that's like a filled in blue"); the close button takes the spot
                // while the pointer is on it.
                if isMarkedBookmark, !showsClose, !isRenaming {
                    Image(systemName: "bookmark.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(NookDesign.Surface.accent)
                        .accessibilityLabel("Bookmarked")
                }
                #endif
            }
            .overlay(alignment: .trailing) {
                if closeZoneActive {
                    HStack(spacing: 0) {
                        // Resets a pinned tab whose page left its pinned URL; sits left of close.
                        if showsReset && isHovering {
                            Button { tabs.resetToHome(item.id) } label: {
                                Image(systemName: "arrow.uturn.backward")
                                    .font(NookDesign.Font.secondary)
                                    .foregroundStyle(.primary)
                                    .frame(width: NookDesign.Tab.height, height: NookDesign.Tab.height)
                                    .background(isResetHovering ? NookDesign.Surface.fillPressed(private: isPrivate) : Color.clear)
                                    .clipShape(NookDesign.Radius.shape(NookDesign.Tab.radius))
                            }
                            .buttonStyle(.plain)
                            .help("Reset to Pinned URL")
                            .onHoverTracking { isResetHovering = $0 }
                        }
                        // Synced loaded tabs: "-" unloads the page; unloaded synced tabs: "x" removes the item;
                        // tabs section: "x" closes.
                        let useUnload = tabs.isSynced(item.id) && !isUnloaded
                        Button(action: {
                            if useUnload { tabs.unload(item.id) } else { tabs.removeAsking(item.id) }
                            // The next row is under the pointer the next frame; let it show its
                            // close button (rows close up at once since 2026-12-14).
                            HoverResync.request(after: 0.03)
                        }) {
                            Image(systemName: useUnload ? "minus" : "xmark")
                                .font(NookDesign.Font.secondary)
                                .foregroundColor(.primary)
                                // A square the row's full height at its right end, the tab's own
                                // corners, so the spot to click is as large as the tab allows
                                // (owner, 2026-12-14: "needs to be larger to match the area of the tab").
                                .frame(width: NookDesign.Tab.height, height: NookDesign.Tab.height)
                                .background(NookDesign.Surface.fill(private: isPrivate))
                                .clipShape(NookDesign.Radius.shape(NookDesign.Tab.radius))
                                // Drawn only while the pointer is on it; the spot still takes the click.
                                .opacity(showsClose ? 1 : 0)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PlainButtonStyle())
                        .help(useUnload ? "Unload" : "Close")
                        .onHoverTracking { hovering in
                            var instant = Transaction()
                            instant.disablesAnimations = true
                            withTransaction(instant) { isCloseHovering = hovering }
                        }
                    }
                    // Out to the row's own edge, past its inner padding.
                    .padding(.trailing, -NookDesign.Spacing.rowPadding)
                }
            }
            .padding(.leading, leadingInset)
            .padding(.trailing, NookDesign.Spacing.rowPadding)
            .frame(height: NookDesign.Tab.height)
            .frame(minWidth: 0, maxWidth: .infinity)
            .overlay {
                if isRenaming {
                    NookDesign.Radius.shape(NookDesign.Tab.radius)
                        .strokeBorder(accentColor, lineWidth: NookDesign.Size.hairlineWidth)
                }
            }
            .nookTabSurface(selected: showsAsCurrent || isMultiSelected, hovered: isHovering)
            // Developer Mode on this tab's site, marked as Arc marks it.
            .overlay {
                if nookSettings.isDeveloperSite(tabs.currentURL(for: item)?.host) {
                    NookDesign.Radius.shape(NookDesign.Tab.radius)
                        .strokeBorder(Color.yellow, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                }
            }
        }
        .buttonStyle(NookTabButtonStyle(onPress: selectOnPress))
        #if os(macOS)
        // Two fingers from left to right bookmark the tab, or take it out, as on the phone.
        .modifier(BookmarkSwipe(isHovering: isHovering, isEnabled: canSwipeToBookmark,
                                isBookmarked: isMarkedBookmark, onCommit: toggleBookmarkFromSwipe))
        #endif
        .padding(.vertical, NookDesign.Tab.verticalInset)
        .onHoverTracking { hovering in
            // Instant both ways (owner, 2026-12-14: no waiting to see things).
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) {
                isHovering = hovering
                if !hovering { isCloseHovering = false }
            }
            // Read by the middle-click handler in AppDelegate. Only clear the slot if
            // it still points at this row, so the enter of the next row wins the race
            // against the exit of this one.
            if hovering {
                windowState.hoveredItemID = item.id
            } else if windowState.hoveredItemID == item.id {
                windowState.hoveredItemID = nil
            }
        }
        .onChange(of: isTextFieldFocused) { _, focused in
            if isRenaming && !focused { commitRename() }
        }
        .onChange(of: isRenaming) { _, renaming in
            if renaming { draftName = title }
        }
        .contextMenu {
            TabContextMenu(itemID: item.id, context: menuContext)
                .environment(windowState)
                .environment(tabs)
                .environment(\.tabActions, actions)
        }
    }

    private var accentColor: Color { actions?.accentColor ?? .accentColor }

    /// The row text: tidied (`TidyTitles`), and a search page's site in a softer tone after its query.
    private func label(_ title: String) -> Text {
        let tidy = tabs.tidyTitle(for: item)
        guard tidy.showsSite, let site = tidy.siteName else { return Text(tidy.title) }
        return Text(tidy.title) + Text("  " + site).foregroundColor(.secondary)
    }

    private var isMultiSelected: Bool {
        windowState.multiSelection.contains(item.id) && tabs.selectedItems(in: windowState).contains(item.id)
    }

    /// Whether the key is down for the click being handled.
    private func clickHolds(_ key: EventModifiers) -> Bool {
        #if os(macOS)
        let flags = NSEvent.modifierFlags
        return key == .command ? flags.contains(.command) : flags.contains(.shift)
        #else
        return false
        #endif
    }

    #if os(macOS)
    /// A tab among the tabs with a page, in a regular window, not being renamed.
    private var canSwipeToBookmark: Bool {
        guard !windowState.isIncognito, !isRenaming, case .tabs = tabs.section(of: item.id) else { return false }
        return tabs.currentURL(for: item) != nil
    }

    private func toggleBookmarkFromSwipe() {
        guard let url = tabs.currentURL(for: item) else { return }
        tabs.toggleBookmark(url: url, title: tabs.title(for: item), in: windowState)
    }

    /// Whether this tab's page is one of the bookmarks; only tabs among the tabs are marked.
    private var isMarkedBookmark: Bool {
        guard !windowState.isIncognito, case .tabs = tabs.section(of: item.id) else { return false }
        return tabs.isBookmarked(tabs.currentURL(for: item), in: windowState)
    }
    #endif

    private var isCurrentTab: Bool {
        tabs.selectedItemID(in: windowState) == item.id
    }

    /// Whether the row is drawn as the current tab: the list's held selection while it holds
    /// one (`heldTabSelection`), else the real one.
    private var showsAsCurrent: Bool {
        heldSelection.map { $0.id == item.id } ?? isCurrentTab
    }

    /// On the phone a row with no plate sits flush with the list's edge, so a long title shows
    /// more of itself (owner, 2026-12-08); a row with a plate keeps the room inside it.
    private var leadingInset: CGFloat {
        #if os(iOS)
        return showsAsCurrent || isMultiSelected || isRenaming ? NookDesign.Spacing.rowPadding : 0
        #else
        return NookDesign.Spacing.rowPadding
        #endif
    }

    private var showsReset: Bool { tabs.hasLeftHome(item.id) }

    /// A plain press on another tab selects it at once; the release then has nothing to do.
    private func selectOnPress() {
        selectedOnPress = false
        guard !isCurrentTab, !clickHolds(.command), !clickHolds(.shift) else { return }
        windowState.multiSelection.clear()
        selectedOnPress = true
        willSelect?()
        tabs.select(item.id, in: windowState)
    }

    private func startRename(_ title: String) {
        draftName = title
        renameState.itemID = item.id
        isTextFieldFocused = true
    }

    /// Empty input clears the custom title.
    private func commitRename() {
        guard isRenaming else { return }
        let name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        renameState.itemID = nil
        isTextFieldFocused = false
        if name != tabs.title(for: item) || name.isEmpty {
            tabs.rename(item.id, name.isEmpty ? nil : name)
        }
    }
}

/// The phone's tab list closes when a tab is picked, and the pick lands on touch-down. Drawing
/// it at once moved the plate and the rows' indents while the list slid away (owner,
/// 2026-12-13: "a weird flash of movement when you tap on a tab… only changes state when the
/// menu is fully closed"). The list holds the selection it showed and the rows draw that.
public struct HeldTabSelection: Equatable {
    public var id: UUID?
    public init(id: UUID?) { self.id = id }
}

public extension EnvironmentValues {
    /// The selection rows draw in place of the real one, while a list holds it.
    @Entry var heldTabSelection: HeldTabSelection? = nil
    /// Called by a row just before a tap selects its tab, so a list can hold what it showed.
    @Entry var tabRowWillSelect: (() -> Void)? = nil
}
