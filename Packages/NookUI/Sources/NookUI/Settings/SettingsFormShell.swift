// Licensed under GPL-3.0. See LICENSE.
import SwiftUI
import NookDesign

/// A settings screen's sections, in a form of their own or bare inside a host's form.
struct SettingsFormShell<Content: View>: View {
    let embedded: Bool
    @ViewBuilder let content: Content

    var body: some View {
        if embedded {
            content
        } else {
            Form { content }
        }
    }
}

extension View {
    /// The note under a settings group. The phone sets its whole form in the large semibold
    /// body, so the note steps back down to stay a note; the Mac's is already small.
    @ViewBuilder
    func settingsFooter() -> some View {
        #if os(iOS)
        font(NookDesign.Font.secondary.weight(.regular))
        #else
        self
        #endif
    }
}
