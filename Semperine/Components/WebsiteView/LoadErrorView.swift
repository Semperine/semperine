// Licensed under GPL-3.0. See LICENSE.
//
//  LoadErrorView.swift
//  Nook
//
//  The page shown when a load fails before anything commits, or when the page's web process
//  gave out. Native buttons, so a page cannot press them, and no way past a bad certificate.
//

import SwiftUI
import NookDesign
import NookWeb

struct LoadErrorView: View {
    @Environment(\.nookPrivateSurfaces) private var isPrivate
    let session: PageSession

    // The text keeps a reading width however wide the page is.
    private static let textWidth: CGFloat = 420, margin: CGFloat = 32

    var body: some View {
        if let error = session.loadError {
            let host = error.url.host ?? error.url.absoluteString
            let copy = Self.copy(for: error, host: host)
            VStack(spacing: NookDesign.Spacing.xxxl) {
                Image(systemName: Self.symbol(for: error))
                    .font(NookDesign.Font.hero)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
                VStack(spacing: NookDesign.Spacing.md) {
                    Text(copy.title)
                        .font(NookDesign.Font.titleLarge)
                        .accessibilityAddTraits(.isHeader)
                    Text(copy.body)
                        .font(NookDesign.Font.bodyRegular)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: Self.textWidth)
                DialogFooter(rightButtons: buttons)
                    .fixedSize()
            }
            .padding(Self.margin)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(NookDesign.Surface.pageBackground(private: isPrivate))
        }
    }

    /// No Return shortcut: it would take Return from the address bar. A restored tab that has not
    /// loaded yet gets no Close, so a launch while offline cannot close it.
    private var buttons: [DialogButton] {
        // The page under a crash is gone, so there is nothing to go back to: Reload only. An
        // unresponsive page is still there and may recover, so Wait takes the error page away.
        switch session.loadError?.kind {
        case .crashed:
            return [DialogButton(text: "Reload", variant: .primary) { session.retryFailedLoad() }]
        case .unresponsive:
            let reload = DialogButton(text: "Reload", variant: .primary) { session.retryFailedLoad() }
            return session.hasCommittedPage ? [DialogButton(text: "Wait") { session.leaveFailedLoad() }, reload] : [reload]
        default:
            break
        }
        let retry = DialogButton(text: "Try Again", variant: .primary) { session.retryFailedLoad() }
        if session.hasCommittedPage {
            return [DialogButton(text: "Go Back") { session.leaveFailedLoad() }, retry]
        }
        if session.isDetached {
            return [DialogButton(text: "Close") { session.leaveFailedLoad() }, retry]
        }
        return [retry]
    }

    private static func copy(for error: PageLoadError, host: String) -> (title: String, body: String) {
        switch error.kind {
        case .offline:
            return ("You're not connected to the internet", "Check your connection, then try again.")
        case .hostNotFound:
            return ("Semperine can't find this site", "No server was found for \(host). Check the address for typos.")
        case .noAnswer:
            return ("This site isn't responding", "\(host) took too long to answer. It may be down.")
        case .certificate:
            return ("This connection is not private",
                    "\(host)'s security certificate isn't valid, so Semperine didn't open it. Someone could be pretending to be this site.")
        case .other:
            return ("This page couldn't be opened", error.message)
        case .crashed:
            return ("This page keeps closing unexpectedly",
                    "Semperine stopped reloading \(host) after it quit several times in a row. Reload to try again.")
        case .unresponsive:
            return ("This page isn't responding", "\(host) has stopped responding. You can wait for it or reload the page.")
        }
    }

    private static func symbol(for error: PageLoadError) -> String {
        switch error.kind {
        case .offline: return "wifi.slash"
        case .hostNotFound: return "questionmark.circle"
        case .noAnswer: return "clock.badge.exclamationmark"
        case .certificate: return "lock.trianglebadge.exclamationmark"
        case .other: return "exclamationmark.circle"
        case .crashed: return "exclamationmark.triangle"
        case .unresponsive: return "hourglass"
        }
    }
}
