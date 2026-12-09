// Licensed under GPL-3.0. See LICENSE.
//
//  TabSwitcher.swift
//  NookiOS
//
//  Every open tab as a picture of its whole page, in a deck: the one in front stands
//  clear, the ones before it pile up behind its leading edge and the next one lies over
//  its trailing edge, each under its icon and title. Swipe across to browse, tap a card
//  to go to it, flick it up to close it. Only the card in front names its page; the
//  others show their icons. Along the foot, in thumb reach: a Tabs and Private switch,
//  then New Tab and Settings as round buttons. Locked private tabs are blurred and
//  untitled under an Unlock button.
//

import SwiftUI
import UIKit
import NookDesign
import NookTabsCore
import NookUI
import NookWeb

struct TabSwitcher: View {
    @EnvironmentObject private var model: BrowserModel
    @Environment(TabsController.self) private var tabs
    @Environment(BrowserWindowState.self) private var window

    @State private var centered: UUID?
    /// The picture the page in front had when the tab view opened: out of date until a new
    /// one arrives, so its card stays clear over the live page till then.
    @State private var stale: UIImage?
    @State private var staleID: UUID?
    /// The card being pulled up to close, and how far along it is, 0 to 1.
    @State private var pulledID: UUID?
    @State private var pull: CGFloat = 0
    /// Which card is in front, as a place in the row: 2.5 is halfway from the third card
    /// to the fourth. Everything in the deck is drawn from this one number. Nil until the
    /// deck is first moved: till then the tab in front is the one that was open.
    @State private var position: CGFloat?
    /// Where the deck stood as a sweep began.
    @State private var sweptFrom: CGFloat?
    /// The tab having its picture taken out of sight, one at a time.
    @State private var developing: UUID?
    /// Tabs already sent for a picture this time round, whether or not one came back.
    @State private var tried: Set<UUID> = []
    /// False for the first frame: the cards then come in one after another, from the right.
    @State private var arrived = false
    /// True while the deck moves on its own, so the move is not felt as a swipe.
    @State private var quiet = false

    /// The Tabs and Private switch's one thumb.
    @Namespace private var switchSpace

    /// The tab in front as the tab view opens, so the deck is drawn on it from the first frame.
    init(start: UUID? = nil) {
        _centered = State(initialValue: start)
    }

    var body: some View {
        let ids = tabs.openOrder(in: window)
        ZStack {
            // No ground of its own: the screen's is already there behind the page, so nothing
            // fades in as the page steps back.
            if let developing, let session = tabs.ensureSession(for: developing) {
                Darkroom(session: session) { develop(ids, after: developing) }
                    // In the window, so the page draws, but off to one side of the screen.
                    .offset(x: 3000)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            // Into private browsing and back, the whole deck changes at once: the old one
            // sinks back and fades as the new one rises into its place.
            VStack(spacing: 0) {
                ZStack(alignment: .top) {
                    Group {
                        if ids.isEmpty && window.isIncognito {
                            privateWelcome
                        } else {
                            content(ids)
                        }
                    }
                    .id(window.id)
                    .transition(Self.deckSwap)
                }
                .frame(maxHeight: .infinity, alignment: .top)
                // The foot stays where it is across the switch, so its thumb can slide.
                foot(locked: isLocked(ids))
            }
            // The same Menu the bar grows into, at the same place and size.
            FloatingMenu()
        }
        .animation(NookDesign.Motion.bouncy, value: model.sheet != nil)
        .onAppear {
            if centered == nil { centered = window.selectedItemID }
            staleID = window.selectedItemID
            stale = window.selectedItemID.flatMap { tabs.session(for: $0)?.switcherSnapshot }
            CardPictures.prune { tabs.item($0) != nil }
            develop(ids, after: nil)
            // After the first frame is drawn, so the cards have somewhere to come in from.
            // The step aside comes a turn later, so it moves on its own spring and not the
            // cards' staggered one.
            DispatchQueue.main.async {
                arrived = true
                DispatchQueue.main.async { stepAside(ids) }
            }
        }
        .onChange(of: centered) { _, _ in if developing == nil { develop(ids, after: nil) } }
        .onChange(of: window.id) { _, _ in
            centered = window.selectedItemID
            position = nil
        }
        .sensoryFeedback(.selection, trigger: centered) { _, _ in !quiet }
    }

    /// As Arc does: the page being left moves at once to the right of the deck, and the tab
    /// before it comes to the front, since that is most often the one wanted. The live page
    /// moves with its card, so the two stay one picture.
    private func stepAside(_ ids: [UUID]) {
        guard let selected = window.selectedItemID, let index = ids.firstIndex(of: selected), index > 0 else { return }
        quiet = true
        withAnimation(Self.aside) {
            position = CGFloat(index - 1)
            centered = ids[index - 1]
            model.cardDrift = CardLayout.current.stride
        }
        DispatchQueue.main.async { quiet = false }
    }

    /// Fast and smooth, with no overshoot.
    private static let aside = Animation.spring(response: 0.34, dampingFraction: 1)
    /// The cards coming in: quick, a touch of give.
    private static let entry = Animation.spring(response: 0.36, dampingFraction: 0.84)

    private func content(_ ids: [UUID]) -> some View {
        let layout = CardLayout.current
        let card = layout.card
        let at = place(in: ids)
        // Only the cards that can be seen: the pile behind the front one is two deep, and
        // past the second card after it the row is off the screen.
        let shown = ids.indices.filter { CGFloat($0) - at > -2.2 && CGFloat($0) - at < 2.2 }
        // Until the page is tucked into its card, that card is clear and the live page shows
        // through it. The pile behind is there from the first frame, cut at the front card's
        // leading edge so none of it is drawn over the page.
        let clearAt = model.pageTucked ? nil : window.selectedItemID.flatMap { ids.firstIndex(of: $0) }
        // Where that clear card stands now: in front, or at the right once the deck steps aside.
        let clearX = clearAt.map { layout.seat(CGFloat($0) - at).x } ?? layout.restX
        // Coming in, the cards to the right of the clear one arrive first, then those to its left.
        let order = shown.filter { $0 != clearAt }.sorted(by: >)
        let locked = isLocked(ids)
        return VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                ForEach(shown, id: \.self) { index in
                    let id = ids[index]
                    if let item = tabs.item(id) {
                        let seat = layout.seat(CGFloat(index) - at)
                        TabCard(
                            item: item,
                            session: tabs.session(for: id),
                            showsPicture: showsPicture(of: id),
                            layout: layout,
                            titleOpacity: locked ? 0 : seat.title,
                            iconOpacity: locked ? 0 : seat.icon,
                            dim: seat.dim,
                            onOpen: { open(id, drift: seat.x - layout.restX) },
                            onPull: { progress in
                                pulledID = progress > 0 ? id : nil
                                pull = progress
                            },
                            onClose: { close(tab: id) },
                            onCloseOthers: { closeOthers(than: id) },
                            onDuplicate: { duplicate(id) }
                        )
                        .frame(width: card.width, height: CardLayout.title + card.height)
                        .mask(alignment: .topLeading) {
                            // A margin all round keeps each card's shade, and a tall one above
                            // keeps a card flicked up to close whole. A card in the pile ends
                            // where the front card begins, in its own unscaled points.
                            let margin: CGFloat = 60
                            let above = layout.screen.height * 2
                            let inPile = clearAt.map { index < $0 } ?? false
                            let cut: CGFloat? = inPile ? max((clearX - seat.x) / max(seat.scale, 0.01), 0) : nil
                            Rectangle()
                                .frame(
                                    width: (cut ?? card.width + margin) + margin,
                                    height: above + CardLayout.title + card.height + margin)
                                .offset(x: -margin, y: -above)
                        }
                        .scaleEffect(seat.scale, anchor: .bottomLeading)
                        .offset(x: seat.x)
                        // The first frame, each card waits off to the right; then in they come,
                        // one after another from the right. The clear card is the page itself.
                        .offset(x: arrived || index == clearAt ? 0 : 70)
                        .opacity(arrived || index == clearAt ? 1 : 0)
                        .animation(
                            Self.entry.delay(Double(order.firstIndex(of: index) ?? 0) * 0.04),
                            value: arrived)
                        // Each card lies over the one before it.
                        .zIndex(Double(index))
                        .transition(.identity)
                        .id(id)
                    }
                }
            }
            .frame(width: layout.screen.width, height: CardLayout.title + card.height, alignment: .topLeading)
            // Locked, the private cards are only shapes and colours, and take no touches.
            .blur(radius: locked ? 26 : 0)
            .allowsHitTesting(!locked)
            .overlay {
                if locked { lockPanel }
            }
            .animation(BrowserModel.privateMotion, value: locked)
            .contentShape(Rectangle())
            .gesture(
                Sweep(
                    onChanged: { across in sweep(across, ids: ids, stride: layout.stride) },
                    onEnded: { across, speed in settle(across, speed: speed, ids: ids, stride: layout.stride) }
                )
            )
            .padding(.top, layout.cardTop - layout.safeTop - CardLayout.title)
            Spacer(minLength: 0)
        }
    }

    /// Where the deck stands: where it was last put, or on the open tab.
    private func place(in ids: [UUID]) -> CGFloat {
        let last = CGFloat(max(ids.count - 1, 0))
        if let position { return min(max(position, -0.5), last + 0.5) }
        let front = centered.flatMap { ids.firstIndex(of: $0) } ?? window.selectedItemID.flatMap { ids.firstIndex(of: $0) }
        return CGFloat(front ?? 0)
    }

    /// The deck follows the finger, card for card, and gives a little past either end.
    private func sweep(_ across: CGFloat, ids: [UUID], stride: CGFloat) {
        let last = CGFloat(max(ids.count - 1, 0))
        let from = sweptFrom ?? place(in: ids)
        if sweptFrom == nil { sweptFrom = from }
        var next = from - across / stride
        if next < 0 { next *= 0.3 }
        if next > last { next = last + (next - last) * 0.3 }
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { position = next }
        front(ids, at: next)
    }

    /// Let go, it comes to rest on a card: the nearest, or the one a flick was headed for.
    private func settle(_ across: CGFloat, speed: CGFloat, ids: [UUID], stride: CGFloat) {
        let last = CGFloat(max(ids.count - 1, 0))
        let now = place(in: ids)
        sweptFrom = nil
        let target = min(max((now - speed * 0.16 / stride).rounded(), 0), last)
        withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) { position = target }
        front(ids, at: target)
    }

    private func front(_ ids: [UUID], at place: CGFloat) {
        let index = Int(place.rounded())
        guard ids.indices.contains(index), centered != ids[index] else { return }
        centered = ids[index]
    }

    /// The page in front is its own picture until it is tucked away, unless a picture taken
    /// just now is already in hand: then card and page are the same thing in the same place.
    private func showsPicture(of id: UUID) -> Bool {
        // Locked, the live page never stands in for its card.
        guard id == window.selectedItemID, !model.pageTucked, !(window.isIncognito && model.privateLocked) else { return true }
        guard id == staleID else { return false }
        return tabs.session(for: id)?.switcherSnapshot !== stale
    }

    /// Closes a tab from the deck, which stays up and closes in on the card beside it: the
    /// next one, or the one before when this was the last. Worked out now, not when the
    /// card was drawn.
    private func close(tab id: UUID) {
        let ids = tabs.openOrder(in: window)
        let index = ids.firstIndex(of: id)
        let beside = index.flatMap { ids.indices.contains($0 + 1) ? ids[$0 + 1] : $0 > 0 ? ids[$0 - 1] : nil }
        withAnimation(NookDesign.Motion.bouncy) {
            pulledID = nil
            pull = 0
            tabs.close(id)
            // The page behind the deck is whichever card is in front.
            if let beside, tabs.item(beside) != nil { tabs.select(beside, in: window) }
            // Whatever is left decides: the card beside it if that is still open, or the
            // page the window fell back to, and the deck comes to rest on that card.
            let left = tabs.openOrder(in: window)
            centered = beside.flatMap { left.contains($0) ? $0 : nil } ?? window.selectedItemID
            position = CGFloat(centered.flatMap { left.firstIndex(of: $0) } ?? 0)
        }
    }

    /// Held on a card: every other tab closes, and the deck comes to rest on this one.
    private func closeOthers(than id: UUID) {
        let others = tabs.openOrder(in: window).filter { $0 != id }
        guard !others.isEmpty else { return }
        withAnimation(NookDesign.Motion.bouncy) {
            tabs.close(others)
            tabs.select(id, in: window)
            centered = id
            position = CGFloat(tabs.openOrder(in: window).firstIndex(of: id) ?? 0)
        }
    }

    /// Held on a card: a copy of the tab, and the deck comes to rest on the copy.
    private func duplicate(_ id: UUID) {
        withAnimation(NookDesign.Motion.bouncy) {
            guard let copy = tabs.duplicate(id, in: window),
                  let at = tabs.openOrder(in: window).firstIndex(of: copy) else { return }
            centered = copy
            position = CGFloat(at)
        }
    }

    static let space = "tab-switcher"
    /// The round buttons here are a size up from a row's: thumb targets, not list controls.
    private static let button = NookDesign.Size.row + 6
    private static let glyph = NookDesign.Size.rowGlyph + 3

    /// The page behind stays the one that was open; the new tab opens from the panel.
    private func compose() {
        close()
        model.wantsCompose = true
    }

    /// Opens a card from where it sits: the page starts over that card, to one side of the
    /// middle if the card is, and grows out of it.
    private func open(_ id: UUID, drift: CGFloat) {
        guard tabs.item(id) != nil else { return }
        tabs.select(id, in: window)
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { model.cardDrift = drift }
        close()
    }

    /// Picks the next tab near the middle that has no picture and sends it to be developed.
    private func develop(_ ids: [UUID], after done: UUID?) {
        developing = nil
        guard model.showsSwitcher, let middle = (centered ?? window.selectedItemID).flatMap({ ids.firstIndex(of: $0) }) else { return }
        for offset in [-1, 1, -2, 2] {
            let index = middle + offset
            guard ids.indices.contains(index) else { continue }
            let id = ids[index]
            guard id != done, id != window.selectedItemID, tabs.item(id)?.url != nil,
                  tabs.session(for: id)?.switcherSnapshot == nil, CardPictures.picture(for: id) == nil,
                  !tried.contains(id) else { continue }
            tried.insert(id)
            developing = id
            return
        }
    }

    private func close() {
        // The page takes its card's place before anything moves.
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { model.pageTucked = false }
        withAnimation(NookDesign.Motion.bouncy) { model.showsSwitcher = false }
    }

    /// The switch between the saved tabs and the private ones, as Chrome has it, then New Tab
    /// and Settings. The card titles already name the pages, so the foot does not name one
    /// again. A tap on a card is the way back to it. The list of tabs is the bar's tabs button.
    private func foot(locked: Bool) -> some View {
        HStack(spacing: NookDesign.Spacing.md) {
            modeSwitch
            // Locked private tabs open nothing new until they are unlocked.
            round("plus", label: "New Tab") { compose() }
                .disabled(locked)
                .opacity(locked ? 0.4 : 1)
            round("gearshape.fill", label: "Settings") { model.present(.settings) }
        }
        .padding(.horizontal, NookDesign.Spacing.xxl)
        .padding(.top, NookDesign.Spacing.md)
        .padding(.bottom, NookDesign.Spacing.sm)
    }

    /// Tabs or Private: one thumb slides between the two. Private, the thumb is the film.
    /// Held, Private offers to close the private tabs.
    private var modeSwitch: some View {
        let isPrivate = window.isIncognito
        return HStack(spacing: 0) {
            segment("square.on.square", "Tabs", on: !isPrivate) {
                guard model.isPrivate else { return }
                withAnimation(BrowserModel.privateMotion) { model.showRegular() }
            }
            segment("eye.slash.fill", "Private", on: isPrivate) {
                guard !model.isPrivate else { return }
                withAnimation(BrowserModel.privateMotion) { model.showPrivate() }
            }
            .contextMenu {
                if model.privateWindow != nil {
                    Button("Close Private Tabs", systemImage: "xmark", role: .destructive) {
                        withAnimation(BrowserModel.privateMotion) { model.closePrivate() }
                    }
                }
            }
        }
        .padding(4)
        .background(NookDesign.Surface.fillPressed, in: Capsule())
        .animation(BrowserModel.privateMotion, value: isPrivate)
    }

    private func segment(_ symbol: String, _ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: NookDesign.Spacing.sm) {
                Glyph(symbol, size: Self.glyph - 3)
                Text(title)
                    .font(NookDesign.Font.body)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(on ? AnyShapeStyle(Color.black) : AnyShapeStyle(.secondary))
            .frame(maxWidth: .infinity)
            .frame(height: Self.button - 8)
            .background {
                if on {
                    Capsule()
                        .fill(title == "Private" ? AnyShapeStyle(NookDesign.Surface.film) : AnyShapeStyle(Color.white))
                        .shadow(color: .black.opacity(0.18), radius: 4, y: 1)
                        .matchedGeometryEffect(id: "thumb", in: switchSpace)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(BouncyPress(scale: 0.96))
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// Locked private tabs: blurred, untitled cards under this. Face ID is asked for only
    /// when Unlock is pressed; the switch's Tabs side leaves without unlocking.
    private var lockPanel: some View {
        VStack(spacing: NookDesign.Spacing.lg) {
            Button {
                Task { await model.unlockPrivate() }
            } label: {
                HStack(spacing: NookDesign.Spacing.md) {
                    Glyph("faceid", size: Self.glyph)
                    Text("Unlock")
                        .font(NookDesign.Font.body)
                }
                .foregroundStyle(Color.black)
                .padding(.horizontal, NookDesign.Spacing.xxl + NookDesign.Spacing.md)
                .frame(height: Self.button)
                .background(NookDesign.Surface.film, in: Capsule())
                .shadow(color: .black.opacity(0.3), radius: 12, y: 4)
                .contentShape(Capsule())
            }
            .buttonStyle(BouncyPress(scale: 0.94))
            Button {
                withAnimation(BrowserModel.privateMotion) { model.closePrivate() }
            } label: {
                Text("Close Private Tabs")
                    .font(NookDesign.Font.body)
                    .foregroundStyle(.secondary)
                    .frame(height: Self.button)
                    .contentShape(Rectangle())
            }
            .buttonStyle(BouncyPress(scale: 0.96))
        }
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
    }

    /// Private tabs locked and some to hide.
    private func isLocked(_ ids: [UUID]) -> Bool {
        window.isIncognito && model.privateLocked && !ids.isEmpty
    }

    /// An empty private deck: what private means here, where the cards will be.
    private var privateWelcome: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            VStack(spacing: NookDesign.Spacing.lg) {
                Glyph("eye.slash.fill", size: NookDesign.Size.row)
                    .foregroundStyle(NookDesign.Surface.film)
                Text("Private")
                    .font(NookDesign.Font.titleLarge)
                    .foregroundStyle(.primary)
                Text("Nothing here is saved to history or synced. These tabs lock when you leave the app; how long they stay open is in Settings.")
                    .font(NookDesign.Font.bodyRegular)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, NookDesign.Spacing.xxl * 2)
            Spacer(minLength: 0)
        }
    }

    /// The deck going into private browsing or back.
    private static let deckSwap = AnyTransition.asymmetric(
        insertion: .scale(scale: 1.04).combined(with: .opacity),
        removal: .scale(scale: 0.94).combined(with: .opacity))

    private func round(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Glyph(symbol, size: Self.glyph)
                .foregroundStyle(.primary)
                .frame(width: Self.button, height: Self.button)
                .background(NookDesign.Surface.fillPressed, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(BouncyPress(scale: 0.86))
        .accessibilityLabel(label)
    }
}

/// Where the cards sit and how big they are, worked out from the screen alone. A card is
/// the whole page, smaller: the page steps back onto its card by one scale about one
/// point, and neither is cut or stretched to fit the other.
struct CardLayout: Sendable {
    let screen: CGSize
    let safeTop: CGFloat
    let safeBottom: CGFloat

    /// The icon and title over a card, and the gap under them.
    static let title: CGFloat = 40
    /// The row of buttons along the foot.
    static let foot: CGFloat = 76

    @MainActor static var current: CardLayout {
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        let insets = window?.safeAreaInsets ?? .zero
        return CardLayout(screen: window?.bounds.size ?? UIScreen.main.bounds.size, safeTop: insets.top, safeBottom: insets.bottom)
    }

    private var room: CGFloat { screen.height - safeTop - safeBottom - Self.foot }
    var scale: CGFloat { min(0.62, max((room - Self.title - 12) / screen.height, 0.4)) }
    var card: CGSize { CGSize(width: screen.width * scale, height: screen.height * scale) }
    /// The top of the cards, on the screen.
    var cardTop: CGFloat { safeTop + Self.title + max((room - Self.title - card.height) * 0.4, 0) }
    /// The leading edge of the card in front: a little right of the middle, so the pile
    /// behind it shows.
    var restX: CGFloat { (screen.width - card.width) / 2 + screen.width * 0.03 }
    /// From one card to the next, and how far a card behind the front one shows.
    var stride: CGFloat { card.width * 0.85 }
    var peek: CGFloat { card.width * 0.27 }

    /// The point that stays put as the page shrinks onto the front card, as a share of the
    /// screen, and the same point as a share of the tab view inside the safe area.
    var pageAnchor: UnitPoint {
        UnitPoint(x: restX / (1 - scale) / screen.width, y: cardTop / (1 - scale) / screen.height)
    }
    var switcherAnchor: UnitPoint {
        UnitPoint(x: pageAnchor.x, y: (cardTop / (1 - scale) - safeTop) / max(screen.height - safeTop - safeBottom, 1))
    }

    /// Where a card sits, `ahead` places after the front one (behind it when negative):
    /// the ones after stand a stride apart, the ones before slide in behind the front
    /// card, no further than a peek, and a second one sits a little deeper still. Each step
    /// back is a touch smaller and darker. Only the card in front shows its title; the
    /// rest show their icons, and the second one back not even that.
    func seat(_ ahead: CGFloat) -> (x: CGFloat, scale: CGFloat, title: CGFloat, icon: CGFloat, dim: CGFloat) {
        let title = max(1 - abs(ahead) * 2.5, 0)
        guard ahead < 0 else { return (restX + ahead * stride, 1, title, 1, 0) }
        let near = min(-ahead, 1)
        let far = min(max(-ahead - 1, 0), 1)
        return (restX - peek * near - 14 * far, 1 - 0.04 * near - 0.03 * far, title, 1 - far, 0.3 * near + 0.15 * far)
    }
}

struct TabCard: View {
    let item: Item
    let session: PageSession?
    /// False while the live page is standing in this card's place, on its way in or out.
    var showsPicture = true
    let layout: CardLayout
    /// The title shows only on the card in front.
    var titleOpacity: CGFloat = 1
    /// The icon fades on the second card back, which lies right under the first.
    var iconOpacity: CGFloat = 1
    /// A card behind the front one is in its shade.
    var dim: CGFloat = 0
    let onOpen: () -> Void
    /// How far toward closed the card is being pulled, 0 to 1, as it changes.
    let onPull: (CGFloat) -> Void
    let onClose: () -> Void
    let onCloseOthers: () -> Void
    let onDuplicate: () -> Void

    @State private var lift: CGFloat = 0
    @State private var isLeaving = false

    static let radius: CGFloat = 26
    /// How far a card's shade reaches over the card to its left.
    private static let shadeWidth: CGFloat = 36
    private static let shape = NookDesign.Radius.shape(radius)
    /// Pulled this far up, letting go closes the tab.
    private static let closeDistance: CGFloat = 130

    private var title: String {
        guard let live = session?.title, !live.isEmpty else { return item.displayTitle }
        return live
    }

    private var pull: CGFloat { min(-lift / Self.closeDistance, 1) }
    private var isArmed: Bool { -lift >= Self.closeDistance }

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: NookDesign.Spacing.md) {
                    ItemFavicon(item: item, session: session)
                        .frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
                        .clipShape(NookDesign.Radius.shape(NookDesign.Radius.xs))
                        .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                        .opacity(iconOpacity)
                    // The same face and weight as the address field.
                    Text(title)
                        .font(NookDesign.Font.body)
                        .lineLimit(1)
                        .opacity(titleOpacity)
                }
                .padding(.leading, 18)
                // The title ends before the next card's icon begins.
                .padding(.trailing, layout.card.width - layout.stride + NookDesign.Spacing.lg)
                .frame(width: layout.card.width, height: CardLayout.title, alignment: .topLeading)

                // The card is there to be tapped whether or not its picture is showing.
                Color.clear
                    .overlay {
                        picture
                            .opacity(showsPicture ? 1 : 0)
                            .animation(nil, value: showsPicture)
                    }
                    .overlay { Color.black.opacity(dim).allowsHitTesting(false) }
                    .frame(width: layout.card.width, height: layout.card.height)
                    .clipShape(Self.shape)
                    .overlay { Self.shape.strokeBorder(NookDesign.Surface.hairline, lineWidth: NookDesign.Size.hairlineWidth) }
                    // Each card throws its shade to the left only, onto the card it lies
                    // over, so the deck reads as a stack. None above or below it. The shade
                    // sits outside the card, so a clear card never darkens the live page.
                    .background(alignment: .leading) {
                        LinearGradient(
                            colors: [.black.opacity(0), .black.opacity(0.22), .black.opacity(0.55)],
                            startPoint: .leading, endPoint: .trailing)
                            .frame(width: Self.shadeWidth)
                            // Fades out toward the top and the foot, under the round corners.
                            .mask {
                                LinearGradient(
                                    stops: [
                                        .init(color: .clear, location: 0),
                                        .init(color: .black, location: 0.1),
                                        .init(color: .black, location: 0.9),
                                        .init(color: .clear, location: 1),
                                    ],
                                    startPoint: .top, endPoint: .bottom)
                            }
                            .offset(x: -Self.shadeWidth)
                            .allowsHitTesting(false)
                    }
                    .contentShape(Self.shape)
                    // A tap, not a button: a pull that ends over the card must not open it.
                    .onTapGesture(perform: onOpen)
                    // Held: what can be done to this tab without opening it.
                    .contextMenu {
                        if let url = session?.url ?? item.url {
                            Button("Copy Link", systemImage: "link") { UIPasteboard.general.setURL(session?.linkForSharing(url) ?? url, localOnly: session?.isPrivate ?? false) }
                        }
                        Button("Duplicate", systemImage: "plus.square.on.square", action: onDuplicate)
                        Button("Close Other Tabs", systemImage: "xmark.square", role: .destructive, action: onCloseOthers)
                        Button("Close Tab", systemImage: "xmark", role: .destructive, action: onClose)
                    }
                    .accessibilityElement()
                    .accessibilityLabel(title)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction(named: "Close Tab", onClose)
            }
            // On its way out the card rises, shrinks and fades together.
            .offset(y: lift)
            .scaleEffect(1 - pull * 0.12)
            .opacity(isLeaving ? 0 : 1 - Double(pull) * 0.35)
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: isArmed)
        // A recognizer of UIKit's own: inside a scroll view SwiftUI's drag waits a beat
        // before it hears a touch, and a quick flick is over by then.
        .gesture(
            PullUp(
                onChanged: { up in
                    guard !isLeaving else { return }
                    lift = -max(up, 0)
                    onPull(pull)
                },
                onEnded: { up, speed in
                    guard !isLeaving else { return }
                    // Far enough, or thrown: either way it goes.
                    if up >= Self.closeDistance || (up > 24 && speed > 600) {
                        isLeaving = true
                        withAnimation(.easeIn(duration: 0.16)) { lift = -Self.closeDistance * 5 }
                        Task {
                            // The row starts closing up while the card is still on its way out.
                            try? await Task.sleep(for: .seconds(0.05))
                            onClose()
                        }
                    } else {
                        withAnimation(NookDesign.Motion.bouncy) {
                            lift = 0
                            onPull(0)
                        }
                    }
                }
            )
        )
    }

    /// The page as it last looked; a tab that has not been on screen shows its icon instead.
    @ViewBuilder
    private var picture: some View {
        // A tab not opened since launch shows the picture kept from last time.
        if let snapshot = session?.switcherSnapshot ?? CardPictures.picture(for: item.id) {
            Color.clear.overlay(alignment: .top) {
                Image(platformImage: snapshot)
                    .resizable()
                    .scaledToFill()
            }
        } else {
            NookDesign.Surface.raised.overlay {
                VStack(spacing: NookDesign.Spacing.lg) {
                    ItemFavicon(item: item, session: session)
                        .frame(width: NookDesign.Size.row, height: NookDesign.Size.row)
                        .clipShape(NookDesign.Radius.shape(NookDesign.Radius.md))
                    Text(item.url?.host() ?? title)
                        .font(NookDesign.Font.secondary)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.horizontal, NookDesign.Spacing.xl)
                }
            }
        }
    }
}

/// A sideways sweep across the deck. It begins only when the finger is plainly headed
/// across, so a card's upward pull is left alone, and it reports how far and how fast.
private struct Sweep: UIGestureRecognizerRepresentable {
    let onChanged: (CGFloat) -> Void
    let onEnded: (_ across: CGFloat, _ speed: CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let across = pan.translation(in: pan.view).x
        switch pan.state {
        case .began, .changed: onChanged(across)
        case .ended: onEnded(across, pan.velocity(in: pan.view).x)
        case .cancelled, .failed: onEnded(across, 0)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let speed = pan.velocity(in: pan.view)
            return abs(speed.x) >= abs(speed.y)
        }
    }
}

/// An upward pull on a card. It begins only when the finger is plainly headed up, so the
/// deck's sideways sweep is left alone, and it reports how far up and how fast.
private struct PullUp: UIGestureRecognizerRepresentable {
    let onChanged: (CGFloat) -> Void
    let onEnded: (_ up: CGFloat, _ speed: CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let up = -pan.translation(in: pan.view).y
        switch pan.state {
        case .changed: onChanged(up)
        case .ended: onEnded(up, -pan.velocity(in: pan.view).y)
        case .cancelled, .failed: onEnded(0, 0)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let speed = pan.velocity(in: pan.view)
            return speed.y < 0 && abs(speed.y) > abs(speed.x) * 1.2
        }
    }
}
