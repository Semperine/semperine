// Licensed under GPL-3.0. See LICENSE.
//
//  RootView.swift
//  NookiOS
//
//  Two layouts chosen by horizontal size class, and the modifiers they share.
//  Compact: the page fills the scene and the bar floats over it. SwiftUI raises
//  the stack's bottom safe area when the keyboard appears, which is what lets
//  the bar ride the keyboard with no keyboard-frame observer. The page keeps its
//  full height and gets a scroll inset instead, so content behind the bar is
//  still reachable, the way Safari does it.
//
//  Typing an address sets the page back: it shrinks into a rounded card over a
//  plain backdrop, so the bar and its suggestions are what is in front.
//

import SwiftUI
import UIKit
import WebKit
import NookDesign
import NookSettings
import NookUI
import NookWeb

struct RootView: View {
    @EnvironmentObject private var model: BrowserModel
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// Ties the tab sheet to the bar it opens from, so it grows out of the bar.
    @Namespace private var chrome

    /// The Appearance setting; nil follows the phone. Private tabs are always dark: their
    /// ground and chrome are a deep navy.
    private var scheme: ColorScheme? {
        if model.isPrivate { return .dark }
        return switch model.settings.appearanceMode {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    /// The page to offer to the user's other devices: a web page, and never a private one.
    private var handoffURL: URL? {
        guard !model.isPrivate, let url = model.selectedSession?.url,
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        return url
    }

    private var showsSheet: Bool {
        model.sheet != nil && sizeClass != .compact
    }

    var body: some View {
        Group {
            if sizeClass == .compact {
                CompactRootView(tabsSource: chrome)
            } else {
                RegularRootView()
            }
        }
        // Every shared modifier stays on this outer view, so the two layouts
        // cannot drift apart.
        // One sheet. `model.sheet` says which of its pages shows, so moving between tabs and
        // settings changes the page in place instead of closing one sheet to open another.
        // On a phone the Menu is never a sheet: the bar grows into it, and the tab view raises
        // the same card.
        .sheet(isPresented: Binding(get: { showsSheet }, set: { if !$0 { model.sheet = nil } })) {
            // A sheet does not inherit the scene's environment values.
            HubSheet()
                .nookEnvironment(model)
                .dialogHost()
        }
        .dialogHost(enabled: !showsSheet)
        // Runs a translation that first needs a language downloaded, for the page in front.
        .background {
            if let session = model.selectedSession { TranslationHost(session: session) }
        }
        // Above both layouts: locked private tabs show nothing, the bar included.
        // Locks and unlocks at once (owner, 2026-12-14: nothing waits to show).
        .overlay { PrivateLockCover() }
        // The home indicator fades away while the app is in use; the bar is the foot of the screen.
        .persistentSystemOverlays(.hidden)
        .background(HapticTaps())
        // A hardware keyboard's shortcuts, Safari's keys.
        .background(KeyCommands())
        .preferredColorScheme(scheme)
        // Private tabs' plates, capsule and round buttons take the private step.
        .environment(\.nookPrivateSurfaces, model.isPrivate)
        .task {
            await model.start()
            model.openDebugSheetIfRequested()
        }
        // Links from other apps open in a new tab, as Safari does.
        .onOpenURL { model.openShared($0) }
        // Handoff: the page in front can be picked up on a Mac or an iPad, and a page handed
        // off from another device opens here. Private pages are never offered.
        .userActivity(NSUserActivityTypeBrowsingWeb, isActive: handoffURL != nil) { activity in
            guard let url = handoffURL else { return }
            activity.webpageURL = url
            activity.title = model.selectedSession?.title
            activity.isEligibleForHandoff = true
        }
        .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
            if let url = activity.webpageURL { model.openFromOutside(url) }
        }
    }
}

struct CompactRootView: View {
    let tabsSource: Namespace.ID

    @EnvironmentObject private var model: BrowserModel
    @State private var barHeight: CGFloat = 0
    @State private var condensed = false
    @State private var isEditing = false
    /// The on-screen keyboard is up. With a hardware keyboard it never comes, and typing keeps
    /// the bar where it rests instead of dropping it into the screen's corners.
    @State private var keyboardShown = false
    /// How light the page is under the status bar.
    @State private var pageTone: PageTone?
    @Environment(\.colorScheme) private var colorScheme


    private var menuOpen: Bool { model.sheet != nil && !model.showsSwitcher }

    /// The search panel coming and going: one curve with no overshoot, so closing is the
    /// opening played in reverse. The page itself no longer steps back for typing (2026-12-07).
    private static let recede = BottomBar.morph
    /// Under the tab view the page shrinks to the size of its card there, about the same
    /// point, so opening the tab view reads as the page stepping back into its place in the row.
    /// The tab view measures its own card, so the two are one picture the whole way.
    private var cardLayout: CardLayout { CardLayout.current }
    private var cardScale: CGFloat { cardLayout.scale }
    private var cardRadius: CGFloat { TabCard.radius / cardLayout.scale }
    private var cardAnchor: UnitPoint { cardLayout.pageAnchor }

    /// The way a bar swipe just sent the pages, for the moment the page changes.
    private var slide: CGFloat {
        guard let slide = model.pageSlide, Date().timeIntervalSince(slide.at) < 0.4 else { return 0 }
        return slide.direction
    }

    /// Over the page the status bar takes the page's tone, dark text on a light page and light
    /// on a dark one, as in Safari. Over the app's own surfaces it follows the app.
    private var statusBarStyle: UIStatusBarStyle {
        let overPage = model.selectedSession != nil && !menuOpen && !isEditing && !model.showsSwitcher
            && !model.pageTucked && !(model.isPrivate && model.privateLocked)
        guard overPage, let pageTone else { return .default }
        return pageTone == .light ? .darkContent : .lightContent
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            if let session = model.selectedSession {
                let shape = PageClip(radius: model.showsSwitcher ? cardRadius : 0, shown: 1)
                WebViewContainer(
                    webView: session.activeWebView,
                    bottomInset: barHeight,
                    slide: slide,
                    onScrollDirection: { condensed = $0 },
                    // No mark on the screen: the pull is felt, not seen.
                    onRefresh: { session.refresh() },
                    // No pinch or double tap for the tab list (owner, 2026-12-08: a tap on a
                    // page's own menu kept opening it). A double tap is the page's own again,
                    // and the list is the bar's swipe up.
                    // No two-finger tap for search (cut 2026-12-13, with its setting).
                    onTwoFingerTap: nil,
                    onTopTone: { pageTone = $0 }
                )
                // Gone at once and back at once: it changes places with its card's picture.
                // Locked private tabs are never shown live.
                .opacity(model.pageTucked || (model.isPrivate && model.privateLocked) ? 0 : 1)
                // A locked private page is not read aloud either.
                .accessibilityHidden(model.isPrivate && model.privateLocked)
                .animation(nil, value: model.pageTucked)
                // Into locked private tabs the page is gone in the same frame, never faded.
                .animation(nil, value: model.isPrivate)
                // Under the tab view the page is a picture: the cards take the touches.
                .allowsHitTesting(!model.showsSwitcher)
                .clipShape(shape)
                .scaleEffect(model.showsSwitcher ? cardScale : 1, anchor: cardAnchor)
                .offset(x: model.showsSwitcher ? model.cardDrift : 0)
                // The page runs under the status bar and under the home indicator, so the
                // bar floats over page, not over a strip of empty window. It keeps its height
                // when the keyboard comes up; WebKit scrolls a focused field into view itself.
                // Asked for outside every zoom: a zoomed view no longer touches the screen's
                // edges, and would be handed only the space between them.
                .ignoresSafeArea(.all, edges: [.top, .bottom])
            } else {
                // No page yet, as on a tab just opened: a blank card stands where it will be.
                // Private, it is the navy ground itself, and under the tab view it is not there.
                Rectangle()
                    .fill(model.isPrivate ? NookDesign.Surface.privateGround : NookDesign.Surface.raised)
                    .opacity(model.showsSwitcher ? 0 : 1)
                    .ignoresSafeArea(.all, edges: [.top, .bottom])
            }

            // Behind the opened Menu the page stays where it is and dims, and a tap on it
            // closes the Menu. Typing, it is covered by the sheet's own colour, light or dark, so
            // the results over it read; private, by the navy ground. Solid: at 93% and even 98% the
            // page's text still read through it (2026-12-11).
            if menuOpen || isEditing {
                (isEditing ? (model.isPrivate ? NookDesign.Surface.privateGround : NookDesign.Surface.sheet) : Color.black.opacity(0.4))
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if isEditing { isEditing = false } else { model.sheet = nil }
                    }
                    .transition(.opacity)
            }

            // Docked a hair inside the screen's edge, home indicator and all; the keyboard
            // still lifts it.
            BottomBar(condensed: $condensed, tabsSource: tabsSource, isEditing: $isEditing)
                // Typing, the bar rides on the keyboard, set in from the sides as it is at rest.
                .padding(.horizontal, menuOpen && !isEditing ? BottomBar.menuGap : BottomBar.sideGap)
                .padding(.bottom, (isEditing && keyboardShown) || menuOpen ? BottomBar.menuGap : BottomBar.footGap)
                .ignoresSafeArea(.container, edges: .bottom)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    // Only the expanded height insets the page, so condensing
                    // does not reflow what you are reading. Suggestions and the
                    // keyboard do not count either.
                    // Nor the Menu, nor the results while typing, which make it tall.
                    guard !condensed, !isEditing, !menuOpen, height < 160 else { return }
                    barHeight = height
                }
        }
        .background(StatusBarStyler(style: statusBarStyle, scheme: colorScheme))
        // One ground for the page stepped back, the tab view and the typing: the same from
        // the first frame of each, so nothing has to fade in behind them.
        // Private, the ground is near black; it swaps at once (owner, 2026-12-14).
        .background {
            ZStack {
                BubbleBackdrop()
                if model.isPrivate {
                    NookDesign.Surface.privateGround.ignoresSafeArea()
                }
            }
        }
        .overlay {
            if model.showsSwitcher {
                TabSwitcher(start: model.selectedSession?.itemID)
                    // The page steps back into its card as the row of cards closes in around
                    // it, and a card opened steps forward into the page: both move together.
                    .transition(
                        .scale(scale: 1 / cardScale, anchor: cardLayout.switcherAnchor)
                            .combined(with: .opacity)
                    )
            }
        }
        .animation(NookDesign.Motion.bouncy, value: model.showsSwitcher)
        .onChange(of: model.showsSwitcher) { _, shown in
            // Back from the tab view the bar is there again, wherever the page was left.
            condensed = false
            if shown {
                model.cardDrift = 0
                Task {
                    // Once the page has finished stepping back into its card.
                    try? await Task.sleep(for: .seconds(0.55))
                    if model.showsSwitcher { model.pageTucked = true }
                }
            } else {
                model.pageTucked = false
            }
        }
        .onChange(of: model.isFinding) { _, finding in
            if finding { model.showsSwitcher = false }
        }
        .onChange(of: model.privateLocked) { _, locked in
            if locked { isEditing = false }
        }
        // A field on the page has the keyboard: the bar steps out of the way, as it does
        // reading down the page, and leaves the keyboard's own bar (Passwords, the arrows,
        // Done) alone over the form. It comes back as the keyboard goes. The bar's own
        // typing, Find and the Menu keep it.
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { note in
            // A hardware keyboard still sends a show for its slim shortcuts bar: count only a
            // keyboard tall enough to be the on-screen one.
            let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
            keyboardShown = (frame?.height ?? 0) > 120
            guard !isEditing, !model.isFinding, model.sheet == nil else { return }
            condensed = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardShown = false
            guard !isEditing, !model.isFinding, model.sheet == nil else { return }
            condensed = false
        }
        .overlay(alignment: .top) {
            if let notice = model.notice {
                NoticeBanner(text: notice)
                    .padding(.top, NookDesign.Spacing.sm)
                    .id(notice)
            }
        }
        .animation(Self.recede, value: isEditing)
        // The tab list, This Page and Settings rise and settle on a spring, and go the same way
        // (owner, 2026-12-15: "put it back"; from build 54 to 84 they came and went at once,
        // and from build 81 only the list moved, which made its close rough).
        .animation(NookDesign.Motion.bouncy, value: model.sheet != nil)
        .onChange(of: model.selectedSession?.itemID) { old, _ in
            condensed = false
            // The page being left keeps a picture of itself for the tabs button and the cards.
            if let old, !model.showsSwitcher { model.tabs.session(for: old)?.captureSwitcherSnapshot() }
        }
    }
}

/// The page's outline: its corners, and how much of its height shows. In the tab view the
/// page is cut to the height of its card.
struct PageClip: Shape {
    var radius: CGFloat
    var shown: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(radius, shown) }
        set { radius = newValue.first; shown = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        var cut = rect
        cut.size.height = rect.height * min(max(shown, 0), 1)
        return RoundedRectangle(cornerRadius: max(radius, 0), style: .continuous).path(in: cut)
    }
}

/// Holds the page, and holds its margins still. UIKit works a view's safe area out from
/// where it sits on the screen, zoom and all, so a page zoomed into its tab card would lose
/// its top margin on the way, lay itself out again and jump. Here the page is told the
/// screen's own margins the whole time: the zoom is only a picture of it.
final class PageHost: UIViewController {
    var keepsMargins = true { didSet { if keepsMargins != oldValue { pin() } } }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        pin()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        pin()
    }

    /// The strip under the status bar is the system's, not the page's. A page that asks to run
    /// edge to edge (`viewport-fit=cover`, as cloudflare.com does) otherwise lays its fixed
    /// header under the clock, where no tap reaches it (owner, 2026-12-16: "I can't reach the
    /// top"). Telling WebKit the strip is covered keeps fixed and sticky elements below it, as
    /// Safari does; the page still scrolls under the status bar. Called for each web view hosted.
    func coverStatusBar(of webView: WKWebView) {
        guard let window = view.window else { return }
        let fills = abs(view.bounds.width - window.bounds.width) < 1
            && abs(view.bounds.height - window.bounds.height) < 1
        let top = keepsMargins && fills ? window.safeAreaInsets.top : 0
        if abs(webView.obscuredContentInsets.top - top) > 0.5 {
            webView.obscuredContentInsets = UIEdgeInsets(top: top, left: 0, bottom: 0, right: 0)
        }
        Self.keepTopClear(webView)
    }

    /// The obscured inset moves where a page starts, not how far up it scrolls. WebKit turns
    /// the scroll view's own safe-area room off for an edge-to-edge page (adjustment `.never`)
    /// and on for any other (`.always`), so scrolled back up, cloudflare.com's header settled
    /// under the clock again (owner, 2026-12-16: "Cloudflare is still broken"). The scroll view
    /// gets the strip as content inset only when the system has not already given it, and is
    /// checked again after each load and as each scroll starts, since the page's choice can change.
    static func keepTopClear(_ webView: WKWebView) {
        let scroll = webView.scrollView
        let fromSystem = scroll.adjustedContentInset.top - scroll.contentInset.top
        let want = max(0, webView.obscuredContentInsets.top - fromSystem)
        guard abs(scroll.contentInset.top - want) > 0.5 else { return }
        let atTop = scroll.contentOffset.y <= -scroll.adjustedContentInset.top + 1
        scroll.contentInset.top = want
        scroll.verticalScrollIndicatorInsets.top = want
        // A page resting at its top stays at its (new) top.
        if atTop { scroll.contentOffset.y = -scroll.adjustedContentInset.top }
    }

    private func pin() {
        guard isViewLoaded, let window = view.window else { return }
        for case let webView as WKWebView in view.subviews { coverStatusBar(of: webView) }
        // Only a page that fills its window has the window's margins to keep.
        let fills = abs(view.bounds.width - window.bounds.width) < 1
            && abs(view.bounds.height - window.bounds.height) < 1
        var next = UIEdgeInsets.zero
        if keepsMargins, fills {
            let want = window.safeAreaInsets
            let has = view.safeAreaInsets
            let extra = additionalSafeAreaInsets
            next = UIEdgeInsets(
                top: want.top - (has.top - extra.top),
                left: want.left - (has.left - extra.left),
                bottom: want.bottom - (has.bottom - extra.bottom),
                right: want.right - (has.right - extra.right))
        }
        let now = additionalSafeAreaInsets
        guard abs(next.top - now.top) > 0.5 || abs(next.bottom - now.bottom) > 0.5
            || abs(next.left - now.left) > 0.5 || abs(next.right - now.right) > 0.5 else { return }
        additionalSafeAreaInsets = next
    }
}

struct WebViewContainer: UIViewControllerRepresentable {
    let webView: WKWebView
    /// How much of the page the floating bar covers.
    let bottomInset: CGFloat
    /// The page keeps the screen's margins while it is zoomed into its card.
    var keepsMargins = true
    /// Which way to slide when the page changes: 1 from the trailing edge, -1 from the leading,
    /// 0 to change in place.
    var slide: CGFloat = 0
    /// True when the reader is moving down the page and the bar should condense.
    var onScrollDirection: ((Bool) -> Void)? = nil
    /// The page is being pulled down past its top: how far, 0 to 1.
    var onPull: ((CGFloat) -> Void)? = nil
    /// The page was pulled down far enough and let go.
    var onRefresh: (() -> Void)? = nil
    /// A pinch inward on a page that is already zoomed all the way out: the tab overview.
    var onPinchIn: (() -> Void)? = nil
    /// Two quick taps on the page: the tab overview, in place of the page's own zoom.
    var onDoubleTap: (() -> Void)? = nil
    /// One tap with two fingers: the address field.
    var onTwoFingerTap: (() -> Void)? = nil
    /// How light the page is under the status bar, each time that changes.
    var onTopTone: ((PageTone) -> Void)? = nil

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> PageHost { PageHost() }

    func updateUIViewController(_ host: PageHost, context: Context) {
        guard let view = host.view else { return }
        host.keepsMargins = keepsMargins
        let coordinator = context.coordinator
        if coordinator.shown !== webView || webView.superview !== view {
            let old = coordinator.shown
            coordinator.shown = webView
            // A page still on its way out from an earlier change goes now.
            for stray in view.subviews where stray !== old && stray !== webView {
                stray.layer.removeAllAnimations()
                stray.transform = .identity
                stray.removeFromSuperview()
            }
            webView.layer.removeAllAnimations()
            webView.transform = .identity
            webView.frame = view.bounds
            webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(webView)
            if let old, old !== webView, old.superview === view {
                if slide != 0, view.window != nil {
                    // The two pages move as one strip: the old one leaves the way the finger
                    // went and the new one follows it in.
                    let width = view.bounds.width + NookDesign.Spacing.xl
                    webView.transform = CGAffineTransform(translationX: slide * width, y: 0)
                    UIView.animate(
                        withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0.5,
                        options: [.allowUserInteraction]
                    ) {
                        webView.transform = .identity
                        old.transform = CGAffineTransform(translationX: -slide * width, y: 0)
                    } completion: { [weak coordinator, weak view] _ in
                        // Unless it has since come back to the front.
                        guard coordinator?.shown !== old else { return }
                        old.transform = .identity
                        if old.superview === view { old.removeFromSuperview() }
                    }
                } else {
                    old.transform = .identity
                    old.removeFromSuperview()
                }
            }
        }
        host.coverStatusBar(of: webView)
        context.coordinator.onScrollDirection = onScrollDirection
        context.coordinator.onPinchIn = onPinchIn
        context.coordinator.onDoubleTap = onDoubleTap
        context.coordinator.onTwoFingerTap = onTwoFingerTap
        context.coordinator.onRefresh = onRefresh
        context.coordinator.onPull = onPull
        context.coordinator.observe(webView.scrollView)
        context.coordinator.watchLoads(webView)
        context.coordinator.claimDoubleTap(onDoubleTap != nil)
        context.coordinator.claimTwoFingers(onTwoFingerTap != nil)
        context.coordinator.toneReader.onTone = onTopTone
        context.coordinator.toneReader.watch(webView)

        let scroll = webView.scrollView
        guard scroll.contentInset.bottom != bottomInset else { return }
        scroll.contentInset.bottom = bottomInset
        scroll.verticalScrollIndicatorInsets.bottom = bottomInset
    }

    /// Reads the scroll direction off the pan gesture rather than observing
    /// contentOffset, which would fire every frame of every scroll.
    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onScrollDirection: ((Bool) -> Void)?
        var onPinchIn: (() -> Void)?
        var onRefresh: (() -> Void)?
        var onDoubleTap: (() -> Void)?
        var onTwoFingerTap: (() -> Void)?
        let toneReader = PageToneReader()
        /// The page in front, so a change of page knows what it is replacing.
        weak var shown: WKWebView?
        private weak var observed: UIScrollView?
        /// Rechecks the top room as each load starts and ends (`PageHost.keepTopClear`).
        private var loads: NSKeyValueObservation?
        private weak var loadsOf: WKWebView?

        func watchLoads(_ webView: WKWebView) {
            guard loadsOf !== webView else { return }
            loadsOf = webView
            loads = webView.observe(\.isLoading, options: [.new]) { web, _ in
                DispatchQueue.main.async { PageHost.keepTopClear(web) }
            }
        }
        var onPull: ((CGFloat) -> Void)?
        /// A pull this far past the top reloads on letting go: a thumb's easy reach.
        private static let pullDistance: CGFloat = 84
        /// How many of the pull's two stops, halfway and all the way, the finger is past.
        private var pullStops = 0
        private let snap = UIImpactFeedbackGenerator(style: .medium)
        private let ease = UIImpactFeedbackGenerator(style: .light)
        private lazy var pinch: UIPinchGestureRecognizer = {
            let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
            pinch.delegate = self
            return pinch
        }()

        private lazy var doubleTap: UITapGestureRecognizer = {
            let tap = UITapGestureRecognizer(target: self, action: #selector(doubleTapped(_:)))
            tap.numberOfTapsRequired = 2
            tap.delegate = self
            return tap
        }()

        private lazy var twoFingers: UITapGestureRecognizer = {
            let tap = UITapGestureRecognizer(target: self, action: #selector(twoFingersTapped(_:)))
            tap.numberOfTouchesRequired = 2
            tap.delegate = self
            return tap
        }()

        func claimTwoFingers(_ claimed: Bool) { twoFingers.isEnabled = claimed }

        @objc private func twoFingersTapped(_ gesture: UITapGestureRecognizer) {
            if gesture.state == .ended { onTwoFingerTap?() }
        }

        /// Ours takes the double tap, and the page's own double-tap zoom stands down, so
        /// the page does not lurch larger on its way into the tab view. Off, it is handed back.
        func claimDoubleTap(_ claimed: Bool) {
            guard let scroll = observed else { return }
            doubleTap.isEnabled = claimed
            for view in [scroll] + scroll.subviews {
                for case let tap as UITapGestureRecognizer in view.gestureRecognizers ?? []
                where tap !== doubleTap && tap.numberOfTapsRequired == 2 && tap.numberOfTouchesRequired == 1 {
                    tap.isEnabled = !claimed
                }
            }
        }

        @objc private func doubleTapped(_ gesture: UITapGestureRecognizer) {
            if gesture.state == .ended { onDoubleTap?() }
        }

        func observe(_ scroll: UIScrollView) {
            guard observed !== scroll else { return }
            observed?.panGestureRecognizer.removeTarget(self, action: nil)
            observed?.removeGestureRecognizer(pinch)
            observed?.removeGestureRecognizer(doubleTap)
            observed?.removeGestureRecognizer(twoFingers)
            observed = scroll
            wasAtEnd = false
            endWatch = scroll.observe(\.contentOffset, options: [.new]) { [weak self] scroll, _ in
                MainActor.assumeIsolated { self?.checkEnd(of: scroll) }
            }
            scroll.bounces = true
            scroll.alwaysBounceVertical = true
            // A pinch past fully zoomed out opens the tab view; the page must not shrink first.
            scroll.bouncesZoom = false
            scroll.panGestureRecognizer.addTarget(self, action: #selector(panned(_:)))
            scroll.addGestureRecognizer(pinch)
            scroll.addGestureRecognizer(doubleTap)
            scroll.addGestureRecognizer(twoFingers)
        }

        /// Rides along with the page's own zoom rather than replacing it.
        nonisolated func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool { true }

        /// The page's own rubber band does the stretching. This reads how far it has gone and
        /// taps at two stops on the way, halfway and all the way, and reloads if let go
        /// past the second.
        private func trackPull(_ gesture: UIPanGestureRecognizer, in scroll: UIScrollView) {
            let past = -(scroll.contentOffset.y + scroll.adjustedContentInset.top)
            let progress = max(0, min(past / Self.pullDistance, 1))
            switch gesture.state {
            case .began:
                pullStops = 0
                snap.prepare()
                ease.prepare()
            case .changed:
                let stops = progress >= 1 ? 2 : progress >= 0.5 ? 1 : 0
                if stops != pullStops {
                    if stops > pullStops {
                        if stops == 2 { snap.impactOccurred() } else { ease.impactOccurred() }
                    } else {
                        ease.impactOccurred(intensity: 0.6)
                    }
                    pullStops = stops
                }
                onPull?(progress)
            case .ended, .cancelled, .failed:
                if gesture.state == .ended, progress >= 1 { onRefresh?() }
                pullStops = 0
                onPull?(0)
            default:
                break
            }
        }

        @objc private func pinched(_ gesture: UIPinchGestureRecognizer) {
            guard gesture.state == .ended, gesture.scale < 0.75, let scroll = observed,
                  // A page that is zoomed in is being zoomed back out, not left.
                  scroll.zoomScale <= scroll.minimumZoomScale + 0.01 else { return }
            onPinchIn?()
        }

        /// The end of the page brings the bar back, as Safari does. The page keeps the bar's
        /// room below its last line whether the bar is up or away, so with it away a page read to
        /// its end stopped over a band of blank page (owner, 2026-12-20, on his own site).
        /// Watched on the offset, since a flick reaches the end after the finger has left.
        private var endWatch: NSKeyValueObservation?
        private var wasAtEnd = false

        private static func isAtEnd(_ scroll: UIScrollView) -> Bool {
            let room = scroll.bounds.height - scroll.adjustedContentInset.top - scroll.adjustedContentInset.bottom
            guard scroll.contentSize.height > room + 1 else { return false }
            return scroll.contentOffset.y + scroll.bounds.height - scroll.adjustedContentInset.bottom
                >= scroll.contentSize.height - 2
        }

        private func checkEnd(of scroll: UIScrollView) {
            let atEnd = Self.isAtEnd(scroll)
            guard atEnd != wasAtEnd else { return }
            wasAtEnd = atEnd
            if atEnd { onScrollDirection?(false) }
        }

        @objc private func panned(_ gesture: UIPanGestureRecognizer) {
            guard let scroll = observed else { return }
            if gesture.state == .began, let web = scroll.superview as? WKWebView {
                PageHost.keepTopClear(web)
            }
            trackPull(gesture, in: scroll)
            // The very top of a page always shows the whole bar; there is nothing to
            // reclaim and the page has not been read into yet.
            if scroll.contentOffset.y <= -scroll.adjustedContentInset.top + 4 || Self.isAtEnd(scroll) {
                onScrollDirection?(false)
                return
            }
            // Any move down the page puts the bar away at once; coming back up takes a
            // plainer move, so a wobble of the thumb does not bring it back.
            let velocity = gesture.velocity(in: scroll).y
            if velocity < -20 {
                onScrollDirection?(true)
            } else if velocity > 80 {
                onScrollDirection?(false)
            }
        }
    }
}
