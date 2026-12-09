// Licensed under GPL-3.0. See LICENSE.
//
//  FindBar.swift
//  NookiOS
//
//  Find on Page, inside the bar where the address was: the words, how many matches,
//  previous and next, and a close mark that clears the highlights. The bar around it
//  draws the surface. Typing searches as it goes; Return puts the keyboard away so the
//  page can be seen, and the bar stays at the foot with the arrows.
//

import SwiftUI
import NookDesign
import NookUI
import NookWeb

struct FindBar: View {
    let session: PageSession
    var isFocused: FocusState<Bool>.Binding
    let onClose: () -> Void

    @State private var text = ""
    @State private var count = 0
    @State private var current = 0
    /// The page has answered for what is typed; until it has, there is no count to show.
    @State private var hasAnswer = false

    var body: some View {
        HStack(spacing: 0) {
            Glyph("magnifyingglass", size: 21)
                .foregroundStyle(.secondary)
                .frame(width: NookDesign.Size.row - NookDesign.Spacing.xs)
            TextField("Find on page", text: $text)
                .focused(isFocused)
                .font(NookDesign.Font.title)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit { isFocused.wrappedValue = false }
            if hasAnswer {
                Text(count == 0 ? "None" : "\(current) of \(count)")
                    .font(NookDesign.Font.secondary)
                    .foregroundStyle(count == 0 ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.secondary))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .fixedSize()
                    .padding(.horizontal, NookDesign.Spacing.md)
                    .transition(.scale(scale: 0.6, anchor: .trailing).combined(with: .opacity))
            }
            BarButton(symbol: "chevron.up", label: "Previous Match", isEnabled: count > 1) { step(forward: false) }
            BarButton(symbol: "chevron.down", label: "Next Match", isEnabled: count > 1) { step(forward: true) }
            Button(action: close) {
                Glyph("xmark", size: NookDesign.Size.rowGlyph)
                    .foregroundStyle(.primary)
                    .frame(width: NookDesign.Size.row, height: NookDesign.Size.row)
                    .background(NookDesign.Surface.fillPressed, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(BouncyPress(scale: 0.85))
            .accessibilityLabel("Done")
            .padding(.leading, NookDesign.Spacing.xs)
        }
        .animation(NookDesign.Motion.press, value: hasAnswer)
        .animation(NookDesign.Motion.press, value: current)
        .animation(NookDesign.Motion.press, value: count)
        .onAppear { isFocused.wrappedValue = true }
        .onChange(of: text) { _, typed in
            guard !typed.isEmpty else {
                session.clearFindInPage()
                hasAnswer = false
                count = 0
                current = 0
                return
            }
            session.findInPage(typed) { result in report(result) }
        }
        // Another tab has its own page; the search does not follow.
        .onChange(of: session.itemID) { _, _ in close() }
        .onDisappear { session.clearFindInPage() }
    }

    private func step(forward: Bool) {
        guard !text.isEmpty else { return }
        if forward {
            session.findNextInPage { result in report(result) }
        } else {
            session.findPreviousInPage { result in report(result) }
        }
    }

    private nonisolated func report(_ result: PageSession.FindResult) {
        guard case .success(let found) = result else { return }
        let total = found.matchCount, index = found.currentIndex
        Task { @MainActor in
            count = total
            current = total == 0 ? 0 : min(max(index, 1), total)
            hasAnswer = !text.isEmpty
        }
    }

    private func close() {
        session.clearFindInPage()
        isFocused.wrappedValue = false
        onClose()
    }
}
