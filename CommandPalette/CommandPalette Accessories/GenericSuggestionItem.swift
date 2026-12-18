// Licensed under GPL-3.0. See LICENSE.
//
//  GenericSuggestionItem.swift
//  Nook
//
//  Created by Maciek Bagiński on 18/08/2025.
//

import SwiftUI
import NookDesign

/// Every row of the palette, as Arc's command bar draws them (owner, 2026-12-13: "needs to be
/// cleaner"): the icon bare, the title, then the site in grey after a dash. No plates or boxes;
/// a hint such as Switch to Tab shows only on the row the pointer or the arrows are on.
struct PaletteRow<Icon: View, Trailing: View>: View {
    let icon: Icon
    let title: String
    var detail: String? = nil
    let trailing: Trailing

    init(title: String, detail: String? = nil, @ViewBuilder icon: () -> Icon, @ViewBuilder trailing: () -> Trailing) {
        self.icon = icon()
        self.title = title
        self.detail = detail
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            icon.frame(width: 20, height: 20)
            HStack(spacing: 6) {
                Text(title)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                // No site after a title that is only the site.
                if let detail, !detail.isEmpty, detail.caseInsensitiveCompare(title) != .orderedSame {
                    Text("— " + detail)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .font(NookDesign.Tab.font)
            Spacer(minLength: 8)
            trailing
        }
        .frame(maxWidth: .infinity)
    }
}

extension PaletteRow where Trailing == EmptyView {
    init(title: String, detail: String? = nil, @ViewBuilder icon: () -> Icon) {
        self.init(title: title, detail: detail, icon: icon) { EmptyView() }
    }
}

/// The quiet hint at a highlighted row's right: words, then an arrow.
struct PaletteRowHint: View {
    let label: String
    var body: some View {
        HStack(spacing: 6) {
            Text(label)
            Image(systemName: "arrow.right")
                .font(.system(size: 11, weight: .bold))
        }
        .font(NookDesign.Font.allo(13, weight: .medium))
        .foregroundStyle(.secondary)
    }
}

/// A site's host as the rows show it: no scheme, no "www.".
func paletteHost(_ url: URL?) -> String? {
    guard let host = url?.host(percentEncoded: false), !host.isEmpty else { return nil }
    return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
}

struct GenericSuggestionItem: View {
    let icon: Image
    let text: String
    var isSelected: Bool = false

    var body: some View {
        PaletteRow(title: text) {
            icon
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }
}
