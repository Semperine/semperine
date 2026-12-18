// Licensed under GPL-3.0. See LICENSE.
//
//  HistoryFavicon.swift
//  Nook
//
//  A history entry's favicon, for the History page. Kept from the library's History list,
//  removed 2026-12-13.
//

import AppKit
import SwiftUI
import NookDesign
import NookWeb
import NookUI

struct HistoryFavicon: View {
    let url: URL
    @State private var favicon: SwiftUI.Image?

    var body: some View {
        (favicon ?? SwiftUI.Image(systemName: "globe"))
            .resizable()
            .scaledToFit()
            .frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
            .foregroundStyle(.secondary)
            // Cancelled when the row scrolls away; the old onAppear Task kept fetching for rows long gone.
            .task(id: FaviconCache.key(for: url)) {
                guard url.scheme == "http" || url.scheme == "https", let host = FaviconCache.key(for: url) else { return }
                if let cached = await FaviconCache.shared.cachedImage(for: host) {
                    favicon = SwiftUI.Image(platformImage: cached)
                    return
                }
                // Only the site's root icon: a history row never requests the page it stands for.
                guard let image = await PageSession.downloadRootIcon(for: url),
                      !Task.isCancelled else { return }
                FaviconCache.shared.store(image, for: host)
                favicon = SwiftUI.Image(platformImage: FaviconCache.shared.image(for: host) ?? image)
            }
    }
}

