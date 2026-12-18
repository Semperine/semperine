// Licensed under GPL-3.0. See LICENSE.
//
//  ExtensionLibraryOverlay.swift
//  Nook
//
//  Created by Bain Gurley on 21/09/2026.
//

import SwiftUI
import NookDesign
import NookWeb

/// Where the URL bar's overflow button sits, reported so the overlay can hang off it.
struct ExtensionLibraryAnchorKey: PreferenceKey {
    static var defaultValue: Anchor<CGRect>?
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

/// The extension library and its overflow menu, drawn inside the window rather than in an
/// `NSPanel`: a key panel gets a heavier window shadow that squares off at its own edge, and
/// in-window needs no event monitors to dismiss.
struct ExtensionLibraryOverlay: View {
    let anchor: Anchor<CGRect>?

    @EnvironmentObject var browserManager: BrowserManager
    @Environment(BrowserWindowState.self) private var windowState
    @State private var isShowingMoreMenu = false
    @State private var appeared = false
    /// The panel's own height, measured, so it is never taller than its rows.
    @State private var contentHeight: CGFloat = 0

    private let menuWidth: CGFloat = 320
    private let gap: CGFloat = 10
    private let notchWidth: CGFloat = 18
    private let notchHeight: CGFloat = 8

    var body: some View {
        GeometryReader { proxy in
            if windowState.isExtensionLibraryVisible,
               let settings = browserManager.nookSettings,
               let anchor {
                let buttonFrame = proxy[anchor]
                // From the address field it drops down; a button on the bottom edge opens it upward.
                let opensDown = buttonFrame.midY < proxy.size.height / 2

                ZStack(alignment: opensDown ? .topLeading : .bottomLeading) {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { close() }

                    // No taller than the window leaves room for: a short window scrolls the
                    // panel rather than cutting off its last rows.
                    let room = opensDown ? proxy.size.height - buttonFrame.maxY - gap * 2 : buttonFrame.minY - gap * 2
                    let library = ExtensionLibraryView(
                        browserManager: browserManager,
                        windowState: windowState,
                        settings: settings,
                        onDismiss: { close() },
                        onShowMoreMenu: { isShowingMoreMenu.toggle() }
                    )
                    HStack(alignment: opensDown ? .top : .bottom, spacing: gap) {
                        // As tall as what it holds (owner, 2026-12-15: a frame with only a
                        // maximum took the whole room and left blank space above and below).
                        let cap = max(room, 200)
                        ScrollView(.vertical) {
                            library
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                        }
                        .scrollIndicators(.never)
                        .scrollDisabled(contentHeight <= cap)
                        .frame(width: menuWidth, height: contentHeight > 0 ? min(contentHeight, cap) : 1)
                        .opacity(contentHeight > 0 ? 1 : 0)
                        .nookFloatingSurface(in: NookDesign.Radius.shape(NookDesign.Radius.xl))
                        // Arc's notch, pointing at the button the panel came from.
                        .overlay(alignment: opensDown ? .topLeading : .bottomLeading) {
                            PanelNotch()
                                .fill(NookDesign.Surface.ground(private: windowState.isIncognito))
                                .frame(width: notchWidth, height: notchHeight)
                                .rotationEffect(.degrees(opensDown ? 0 : 180))
                                .offset(x: buttonFrame.midX - originX(buttonFrame: buttonFrame, container: proxy.size) - notchWidth / 2,
                                        y: opensDown ? -(notchHeight - 1) : notchHeight - 1)
                        }

                        if isShowingMoreMenu {
                            MoreMenuView(
                                browserManager: browserManager,
                                windowState: windowState,
                                onDismiss: { isShowingMoreMenu = false }
                            )
                            .nookFloatingSurface(in: NookDesign.Radius.shape(NookDesign.Radius.lg))
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    // Grows out of the button, smooth but quick, as the sidebar slides (owner,
                    // 2026-12-14: at once felt abrupt for it); it fades out the same way.
                    .scaleEffect(appeared ? 1 : 0.94, anchor: UnitPoint(
                        x: (buttonFrame.midX - originX(buttonFrame: buttonFrame, container: proxy.size)) / menuWidth,
                        y: opensDown ? 0 : 1))
                    .opacity(appeared ? 1 : 0)
                    .onAppear { withAnimation(NookDesign.Motion.standard) { appeared = true } }
                    .onDisappear { appeared = false }
                    .offset(x: originX(buttonFrame: buttonFrame, container: proxy.size),
                            y: opensDown ? buttonFrame.maxY + gap : -(proxy.size.height - buttonFrame.minY + gap))
                }
                .transition(.opacity)
                .onExitCommand { close() }
                .onChange(of: windowState.selectedItemID) { _, _ in close() }
            }
        }
        .animation(NookDesign.Motion.standard, value: windowState.isExtensionLibraryVisible)
        .ignoresSafeArea()
    }

    /// Centred over the button, clamped so a narrow window cannot push it off screen. Centring
    /// uses the library's own width, not the pair's, so the library stays put when the overflow
    /// menu opens beside it.
    private func originX(buttonFrame: CGRect, container: CGSize) -> CGFloat {
        let preferred = buttonFrame.midX - menuWidth / 2
        let maxX = max(gap, container.width - menuWidth - gap)
        return min(max(gap, preferred), maxX)
    }

    private func close() {
        isShowingMoreMenu = false
        // Fades on the overlay's own animation, as it opened.
        windowState.isExtensionLibraryVisible = false
    }
}

/// A small rounded triangle pointing up.
private struct PanelNotch: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.minY), control: CGPoint(x: rect.midX - rect.width * 0.18, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY), control: CGPoint(x: rect.midX + rect.width * 0.18, y: rect.minY))
        path.closeSubpath()
        return path
    }
}
