// Licensed under GPL-3.0. See LICENSE.
//
//  TranslationHost.swift
//  Semperine
//
//  The invisible view whose .translationTask runs a page's translation when its language
//  still has to be downloaded: only a session from a view can show the system's download
//  prompt. Installed languages run without it (`PageSession+Translate.swift`).
//

import SwiftUI
import Translation
import NookWeb

struct TranslationHost: View {
    let session: PageSession

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .translationTask(session.translationRequest) { translator in
                await session.runTranslation(with: translator)
            }
            // Keyed by the page, so changing tab ends the old page's task.
            .id(session.itemID)
    }
}
