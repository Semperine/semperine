// Licensed under GPL-3.0. See LICENSE.
//
//  TranslationMark.swift
//  NookUI
//
//  The sign in the address that a page is in another language and is shown translated. While
//  the first pass runs, a ring round the glyph fills in the accent, so a slow page reads as
//  working rather than stuck (owner, 2026-12-18: "we needed some way to show that it's
//  working"). Shared by the phone's bar and the Mac's sidebar address.
//

import SwiftUI
import NookDesign
import NookWeb

public struct TranslationMark: View {
    let session: PageSession
    var size: CGFloat

    public init(session: PageSession, size: CGFloat = 20) {
        self.session = session
        self.size = size
    }

    public var body: some View {
        if session.isTranslated {
            let progress = session.translationProgress
            ZStack {
                if let progress {
                    Circle()
                        .stroke(NookDesign.Surface.accent.opacity(0.2), lineWidth: 2)
                    Circle()
                        .trim(from: 0, to: max(0.04, progress))
                        .stroke(NookDesign.Surface.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 0.2), value: progress)
                }
                Image(systemName: "translate")
                    .font(.system(size: size * (progress == nil ? 0.8 : 0.5), weight: .semibold))
                    .foregroundStyle(progress == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(NookDesign.Surface.accent))
            }
            .frame(width: size, height: size)
            .accessibilityElement()
            .accessibilityLabel(progress == nil ? "Translated" : "Translating")
            .accessibilityValue(progress.map { "\(Int($0 * 100)) percent" } ?? PageSession.translationTargetName)
        }
    }
}
