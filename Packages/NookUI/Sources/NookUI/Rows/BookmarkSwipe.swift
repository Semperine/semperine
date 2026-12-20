// Licensed under GPL-3.0. See LICENSE.
//
//  BookmarkSwipe.swift
//
//  A two-finger swipe from left to right on a Mac tab row bookmarks the tab, or takes a marked
//  one out of the bookmarks, as a swipe does on the phone (owner, 2026-12-19: "mimic the phone
//  behavior of tabs on desktop where like if you swipe from left to right it'll show you the
//  bookmark option or it'll just do it automatically"). The row follows the fingers and shows
//  the bookmark behind it; past the threshold it ticks and lights, and letting go does it.
//  Right to left does nothing: the close button on hover is that.
//

#if os(macOS)
import SwiftUI
import AppKit
import NookDesign

struct BookmarkSwipe: ViewModifier {
    /// Whether the pointer is on the row; the swipe listens only then.
    let isHovering: Bool
    /// Whether a swipe may act on this row at all.
    let isEnabled: Bool
    /// Whether the row's page is already a bookmark: the swipe then takes it out.
    let isBookmarked: Bool
    let onCommit: () -> Void

    @State private var offset: CGFloat = 0
    @State private var tracker = Tracker()

    /// How far the row must travel before letting go bookmarks it.
    static let threshold: CGFloat = 64
    /// Past this the row follows the fingers only a little.
    static let reach: CGFloat = 88

    func body(content: Content) -> some View {
        content
            .offset(x: offset)
            .background(alignment: .leading) {
                if offset > 0 {
                    let armed = offset >= Self.threshold
                    Image(systemName: isBookmarked ? "bookmark.slash.fill" : "bookmark.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(armed ? Color.white : NookDesign.Surface.accent)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(armed ? NookDesign.Surface.accent : Color.clear))
                        .padding(.leading, NookDesign.Spacing.rowPadding)
                        .opacity(min(1, offset / (Self.threshold * 0.6)))
                        .accessibilityHidden(true)
                }
            }
            .onChange(of: isHovering && isEnabled, initial: true) { _, listening in
                if listening { start() } else { stop() }
            }
            .onDisappear { stop() }
    }

    private func start() {
        guard tracker.monitor == nil else { return }
        tracker.monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            handle(event) ? nil : event
        }
    }

    private func stop() {
        if let monitor = tracker.monitor { NSEvent.removeMonitor(monitor) }
        tracker.monitor = nil
        // A swipe cut off by the pointer leaving settles back.
        if tracker.axis == .horizontal || offset != 0 { settle(commit: false) }
        tracker.axis = nil
    }

    /// Returns true when the event is the swipe's and must not scroll the list.
    private func handle(_ event: NSEvent) -> Bool {
        guard event.hasPreciseScrollingDeltas else { return false }
        // The momentum after a sideways swipe is the swipe's too.
        if !event.momentumPhase.isEmpty { return tracker.lastWasHorizontal }
        if event.phase.contains(.began) {
            tracker.axis = nil
            tracker.travel = 0
            tracker.ticked = false
            tracker.began = true
        }
        let dx = event.scrollingDeltaX, dy = event.scrollingDeltaY
        // Fingers to the right read as positive whatever the scrolling direction setting.
        let fingers = event.isDirectionInvertedFromDevice ? dx : -dx
        // Only a gesture that started on this row can be its swipe: a list scrolled under the
        // pointer brings rows in mid-gesture.
        if tracker.axis == nil, tracker.began, event.phase.contains(.began) || event.phase.contains(.changed) {
            if abs(dx) + abs(dy) < 1 { return false }
            tracker.began = false
            tracker.axis = abs(dx) > abs(dy) * 1.2 && fingers > 0 ? .horizontal : .vertical
            tracker.lastWasHorizontal = tracker.axis == .horizontal
        }
        guard tracker.axis == .horizontal else {
            if event.phase.contains(.ended) || event.phase.contains(.cancelled) { tracker.axis = nil }
            return false
        }
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            tracker.began = false
            settle(commit: event.phase.contains(.ended) && tracker.travel >= Self.threshold)
            tracker.axis = nil
            return true
        }
        tracker.travel = max(0, tracker.travel + fingers)
        let shown = tracker.travel <= Self.reach ? tracker.travel : Self.reach + (tracker.travel - Self.reach) * 0.2
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { offset = shown }
        let armed = tracker.travel >= Self.threshold
        if armed != tracker.ticked {
            tracker.ticked = armed
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        return true
    }

    private func settle(commit: Bool) {
        if commit { onCommit() }
        tracker.travel = 0
        tracker.ticked = false
        withAnimation(NookDesign.Motion.standard) { offset = 0 }
    }

    /// What the monitor keeps between events; none of it is drawn.
    private final class Tracker {
        enum Axis { case horizontal, vertical }
        var monitor: Any?
        var axis: Axis?
        var travel: CGFloat = 0
        var ticked = false
        var lastWasHorizontal = false
        var began = false
    }
}
#endif
