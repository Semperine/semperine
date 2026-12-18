// Licensed under GPL-3.0. See LICENSE.
//
//  AddressField.swift
//  NookiOS
//
//  The address inside the bar. Idle, it is the host: centred, or in the phone's bar
//  at the left after the site's icon, with the rest of the address dim after it. Editing, it is the full URL with everything
//  selected, so the first key typed replaces it, as on the Mac. The bar around it
//  draws the surface and the buttons.
//

import SwiftUI
import NookDesign
import NookUI
import NookWeb

struct AddressField: View {
    let session: PageSession?
    @Binding var text: String
    @FocusState.Binding var isFocused: Bool
    /// Typing for a new tab starts from nothing rather than from this page's address.
    var startsEmpty = false
    /// The rest of a site's name after what was typed, shown pale after it; Go takes it.
    var completion: String? = nil
    /// Raised when words are put in the field from outside, as a suggestion's arrow does:
    /// the caret moves to their end rather than keeping a selection of the old text.
    var caretToEnd = 0
    /// Buttons that belong inside the field while it is being typed in. Without them the
    /// field offers a clear button instead.
    var accessories: AnyView? = nil
    /// What the empty field says.
    var prompt = "Search or address"
    /// At rest the field leads with the site's icon and sets the host at the left.
    var showsFavicon = false
    /// Room kept clear at each end of the resting label, for what the bar lays over it.
    var idleInset: CGFloat = 0
    let onSubmit: () -> Void

    @State private var selection: TextSelection?

    /// The address at rest in the phone's bar: a point smaller and a weight lighter than the
    /// body, so it stays quieter than the page (owner, 2026-12-08: the host was overpowering).
    private static let restingFont = NookDesign.Font.allo(17, weight: .medium)

    /// What the field shows when it is not being edited: the host, without a leading "www.".
    private var idleText: String {
        guard let url = session?.url else { return "" }
        guard let host = url.host() else { return url.absoluteString }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// The rest of the address after the host, shown dim after it in the phone's bar, as on
    /// the Mac (owner, 2026-12-08). A site's home page has none.
    private var idlePath: String {
        guard let url = session?.url, url.host() != nil else { return "" }
        let path = url.path(percentEncoded: false)
        return path == "/" ? "" : path
    }

    var body: some View {
        HStack(spacing: NookDesign.Spacing.xs) {
            TextField(prompt, text: $text, selection: $selection)
                .focused($isFocused)
                .font(NookDesign.Font.body)
                .keyboardType(.webSearch)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .onSubmit(onSubmit)
                // A keyboard's Escape and VoiceOver's scrub leave typing, as a pull down does.
                .onKeyPress(.escape) {
                    isFocused = false
                    return .handled
                }
                .accessibilityAction(.escape) { isFocused = false }
                .foregroundStyle(.primary)
                .overlay(alignment: .leading) {
                    if isFocused, let completion, !text.isEmpty {
                        // The typed part is drawn clear, so the pale rest starts where it ends.
                        (Text(text).foregroundStyle(Color.clear) + Text(completion).foregroundStyle(.tertiary))
                            .font(NookDesign.Font.body)
                            .lineLimit(1)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                // At rest the field is out of sight under the label below. The two never
                // slide into one another: each stays where it is and they trade places.
                .opacity(isFocused ? 1 : 0)

            if isFocused, let accessories {
                accessories
            } else if isFocused, !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.tertiary)
                        .frame(width: NookDesign.Size.row, height: NookDesign.Size.bottomBar)
                }
                .buttonStyle(BouncyPress())
                .accessibilityLabel("Clear")
            }
        }
        .frame(height: NookDesign.Size.bottomBar)
        .overlay {
            if !isFocused {
                HStack(spacing: NookDesign.Spacing.md) {
                    if showsFavicon, let session, !idleText.isEmpty {
                        session.favicon
                            .resizable()
                            .scaledToFit()
                            .frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
                            .clipShape(NookDesign.Radius.shape(NookDesign.Radius.xs))
                    }
                    if showsFavicon, !idleText.isEmpty {
                        // Two texts, as on the Mac: a narrow bar cuts the path first, then the
                        // host's head, so `accounts.google.com.x.evil.tld` keeps `evil.tld`.
                        HStack(spacing: 0) {
                            Text(idleText)
                                .foregroundStyle(.primary)
                                .truncationMode(.head)
                                .layoutPriority(1)
                            Text(idlePath)
                                .foregroundStyle(.tertiary)
                                .truncationMode(.tail)
                        }
                        .font(Self.restingFont)
                        .lineLimit(1)
                    } else {
                        Text(idleText.isEmpty ? prompt : idleText)
                            .font(NookDesign.Font.body)
                            .foregroundStyle(idleText.isEmpty ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    if showsFavicon { Spacer(minLength: 0) }
                    // Translated, or filling its ring while translating.
                    if showsFavicon, let session, !idleText.isEmpty {
                        TranslationMark(session: session)
                    }
                }
                .padding(.leading, showsFavicon ? NookDesign.Spacing.xl : idleInset)
                .padding(.trailing, idleInset)
                .allowsHitTesting(false)
            }
        }
        .onChange(of: isFocused) { _, focused in
            // Editing starts on the whole URL, all of it selected, and ends back on the host.
            text = focused ? (startsEmpty ? "" : session?.url.absoluteString ?? "") : idleText
            guard focused else { return selection = nil }
            // The field lays the new text out first; a selection set in the same pass is dropped.
            // Keys typed before it lands win: selecting then would cover the address and the
            // typing with a range measured on the address alone (seen in the simulator, 2026-12-13).
            let address = text
            DispatchQueue.main.async {
                guard isFocused, text == address else { return }
                selection = TextSelection(range: text.startIndex..<text.endIndex)
            }
        }
        .onChange(of: caretToEnd) { _, _ in
            DispatchQueue.main.async {
                selection = TextSelection(insertionPoint: text.endIndex)
            }
        }
        .onChange(of: session?.url) { _, _ in
            guard !isFocused else { return }
            text = idleText
        }
        .onAppear { text = idleText }
    }
}
