// Licensed under GPL-3.0. See LICENSE.
//
//  TabSuggestionItem.swift
//  Nook
//
//  Created by Maciek Bagiński on 18/08/2025.
//

import SwiftUI
import NookDesign
import NookWeb
import NookUI

/// An open tab: its favicon, title and site, with Switch to Tab only while highlighted.
struct TabSuggestionItem: View {
    let tab: SearchManager.TabMatch
    var isSelected: Bool = false

    var body: some View {
        PaletteRow(title: tab.title, detail: paletteHost(tab.url)) {
            tab.favicon
                .resizable()
                .scaledToFit()
                .foregroundStyle(.secondary)
                .frame(width: 16, height: 16)
        } trailing: {
            if isSelected { PaletteRowHint(label: "Switch to Tab") }
        }
    }
}
