// Licensed under GPL-3.0. See LICENSE.
//
//  FindBarView.swift
//  Nook
//
//  Created by Jonathan Caudill on 28/12/2024.
//

import SwiftUI
import NookDesign
import NookUI

struct FindBarView: View {
    @Environment(\.nookPrivateSurfaces) private var isPrivate
    @ObservedObject var findManager: FindManager
    @FocusState private var isTextFieldFocused: Bool

    // Hover states for buttons
    @State private var isUpButtonHovered = false
    @State private var isDownButtonHovered = false
    @State private var isCloseButtonHovered = false

    /// The match count in words, for VoiceOver.
    private var findCountDescription: String {
        if findManager.matchCount > 0 {
            return "Match \(findManager.currentMatchIndex) of \(findManager.matchCount)"
        }
        return findManager.searchText.isEmpty ? "" : "No matches"
    }

    var body: some View {
        // Transparent background for tap-outside-to-dismiss
        ZStack {
            // Use a GeometryReader to place tap area only around the findbar
            Color.clear
                .allowsHitTesting(false)

            VStack {
                HStack {
                    Spacer()
                    HStack(spacing: 8) {
                        // Search icon + text field - integrated without sub-box
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                                .foregroundColor(.secondary)
                                .font(.system(size: 15, weight: .medium))

                            TextField("Find in page", text: $findManager.searchText)
                                .textFieldStyle(.plain)
                                .font(NookDesign.Tab.font)
                                .frame(width: 180)
                                .focused($isTextFieldFocused)
                                .onSubmit {
                                    findManager.findNext()
                                }
                                // Shift-Return goes back a match, as in Safari. Left alone while an
                                // input method is composing, when Return confirms the marked text.
                                .onKeyPress(keys: [.return]) { press in
                                    guard press.modifiers.contains(.shift),
                                          (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() != true
                                    else { return .ignored }
                                    findManager.findPrevious()
                                    return .handled
                                }
                                .onChange(of: findManager.searchText) { _, newValue in
                                    findManager.search(for: newValue, in: findManager.currentSession)
                                }
                        }

                        // Match count - always present to maintain consistent width
                        Group {
                            if findManager.matchCount > 0 {
                                Text("\(findManager.currentMatchIndex) of \(findManager.matchCount)")
                                    .font(NookDesign.Font.allo(13, weight: .medium).monospacedDigit())
                                    .foregroundColor(.secondary)
                            } else if !findManager.searchText.isEmpty {
                                Text("0/0")
                                    .font(NookDesign.Font.allo(13, weight: .medium).monospacedDigit())
                                    .foregroundColor(.secondary)
                            } else {
                                // Placeholder to maintain width when empty
                                Text("0/0")
                                    .font(NookDesign.Font.allo(13, weight: .medium).monospacedDigit())
                                    .foregroundColor(.clear)
                                    .accessibilityHidden(true)
                            }
                        }
                        .frame(minWidth: 40)
                        .accessibilityLabel(findCountDescription)
                        // The count changes as the field is typed in and the matches are stepped
                        // through, with the focus in the field: VoiceOver is told each new count.
                        .onChange(of: findCountDescription) { _, text in
                            guard !findManager.searchText.isEmpty else { return }
                            AccessibilityNotification.Announcement(text).post()
                        }

                        // Navigation buttons - with hover reactivity
                        HStack(spacing: 6) {
                            Button(action: {
                                findManager.findPrevious()
                            }) {
                                Image(systemName: "chevron.up")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(isUpButtonHovered ? .primary : .secondary)
                                    .frame(width: 28, height: 28)
                                    .background(NookDesign.Surface.fillPressed(private: isPrivate), in: Circle())
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Previous Match")
                            .help("Previous Match")
                            .disabled(findManager.searchText.isEmpty)
                            .onHoverTracking { hovering in
                                withAnimation(NookDesign.Motion.hover(hovering)) {
                                    isUpButtonHovered = hovering
                                }
                            }

                            Button(action: {
                                findManager.findNext()
                            }) {
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(isDownButtonHovered ? .primary : .secondary)
                                    .frame(width: 28, height: 28)
                                    .background(NookDesign.Surface.fillPressed(private: isPrivate), in: Circle())
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Next Match")
                            .help("Next Match")
                            .disabled(findManager.searchText.isEmpty)
                            .onHoverTracking { hovering in
                                withAnimation(NookDesign.Motion.hover(hovering)) {
                                    isDownButtonHovered = hovering
                                }
                            }
                        }

                        // Close button - with hover reactivity
                        Button(action: {
                            findManager.hideFindBar()
                        }) {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(isCloseButtonHovered ? .primary : .secondary)
                                .frame(width: 28, height: 28)
                                .background(NookDesign.Surface.fillPressed(private: isPrivate), in: Circle())
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Close Find")
                        .help("Close Find")
                        .onHoverTracking { hovering in
                            withAnimation(NookDesign.Motion.hover(hovering)) {
                                isCloseButtonHovered = hovering
                            }
                        }
                    }
                    // A pill as tall as the phone's fields, with round buttons as This Page's.
                    .padding(.leading, 16)
                    .padding(.trailing, 9)
                    .frame(height: 46)
                    .nookFloatingSurface(in: NookDesign.Radius.shape(23))
                    .padding(.trailing, 16)
                }
                .padding(.top, 12)

                Spacer()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        findManager.hideFindBar()
                    }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Fade and blur out on hide
        .opacity(findManager.isFindBarVisible ? 1 : 0)
        .blur(radius: findManager.isFindBarVisible ? 0 : 8)
        .allowsHitTesting(findManager.isFindBarVisible)
        // Hidden, it is out of the Tab order and VoiceOver's reach too, not only out of sight.
        .disabled(!findManager.isFindBarVisible)
        .accessibilityHidden(!findManager.isFindBarVisible)
        // Focus management
        .onChange(of: findManager.isFindBarVisible) { _, isVisible in
            if isVisible {
                DispatchQueue.main.async {
                    isTextFieldFocused = true
                }
            } else {
                isTextFieldFocused = false
            }
        }
    }
}
