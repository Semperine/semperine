// Licensed under GPL-3.0. See LICENSE.
//
//  ImportStage.swift
//  Nook
//
//  Created by Maciek Bagiński on 19/02/2026.
//

import NookDesign
import SwiftUI

enum Browsers {
    case arc
    case chrome
    case safari
    case dia
    case firefox
    case zen
}

struct ImportStage: View {
    @Binding var selectedBrowser: Browsers

    var body: some View {
        VStack(spacing: 24) {
            Text("Bring your tabs and bookmarks")
                .font(NookDesign.Font.display)
                .foregroundStyle(.primary)
            HStack(spacing: 14) {
                browserButton(icon: "globe", name: "Arc", browser: .arc)
                browserButton(icon: "safari", name: "Safari", browser: .safari)
                browserButton(icon: "globe", name: "Dia", browser: .dia)
            }
        }
    }

    @ViewBuilder
    private func browserButton(icon: String, name: String, browser: Browsers) -> some View {
        Button {
            selectedBrowser = browser
        } label: {
            // This Page's tiles, larger: a bare glyph over the name on a raised card, ringed and
            // lit in the accent when chosen.
            let chosen = selectedBrowser == browser
            VStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(chosen ? AnyShapeStyle(NookDesign.Surface.accent) : AnyShapeStyle(.secondary))
                    .frame(height: 28)
                Text(name)
                    .font(NookDesign.Font.allo(15, weight: .semibold))
                    .foregroundStyle(.primary)
            }
            .frame(width: 112, height: 96)
            .background(NookDesign.Surface.raised, in: NookDesign.Radius.shape(NookDesign.Radius.xl))
            .overlay {
                NookDesign.Radius.shape(NookDesign.Radius.xl)
                    .strokeBorder(NookDesign.Surface.accent, lineWidth: chosen ? 2 : 0)
            }
            .contentShape(NookDesign.Radius.shape(NookDesign.Radius.xl))
            .animation(NookDesign.Motion.spring, value: chosen)
        }
        .buttonStyle(ScaleButtonStyle())
    }
}
