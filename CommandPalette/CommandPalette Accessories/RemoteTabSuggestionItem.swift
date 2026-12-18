// Licensed under GPL-3.0. See LICENSE.
//
//  RemoteTabSuggestionItem.swift
//  Nook
//
//  Created by Maciek Bagiński on 18/08/2025.
//

import SwiftUI
import NookDesign
import NookWeb
import NookUI

/// A tab open on another device, with that device's name in place of the site.
struct RemoteTabSuggestionItem: View {
    let tab: SearchManager.RemoteTabMatch
    var isSelected: Bool = false

    var body: some View {
        PaletteRow(title: tab.title, detail: tab.deviceName) {
            Image(systemName: "laptopcomputer")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }
}
