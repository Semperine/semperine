// Licensed under GPL-3.0. See LICENSE.
//
//  Darkroom.swift
//  NookiOS
//
//  A tab that has never been on screen has no picture for its card. While the tab view is
//  up, such a tab near the middle is loaded here, out of sight, long enough to have its
//  picture taken, then put away again so it costs no memory. One at a time.
//

import SwiftUI
import WebKit
import NookWeb

struct Darkroom: UIViewRepresentable {
    let session: PageSession
    /// Called once the picture is taken, or the page gave none in time.
    let onDone: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let host = UIView()
        host.isUserInteractionEnabled = false
        host.clipsToBounds = true
        return host
    }

    func updateUIView(_ host: UIView, context: Context) {
        let coordinator = context.coordinator
        guard coordinator.session !== session else { return }
        coordinator.finish(host: host)
        coordinator.begin(session, in: host, onDone: onDone)
    }

    static func dismantleUIView(_ host: UIView, coordinator: Coordinator) {
        coordinator.finish(host: host)
    }

    @MainActor
    final class Coordinator {
        weak var session: PageSession?
        private var work: Task<Void, Never>?
        private var wasUnloaded = false

        func begin(_ session: PageSession, in host: UIView, onDone: @escaping () -> Void) {
            self.session = session
            wasUnloaded = session.isUnloaded
            let webView = session.activeWebView
            session.loadWebViewIfNeeded()
            // Only a page nobody is showing: one already on screen is left where it is.
            guard webView.superview == nil else { return onDone() }
            webView.frame = host.bounds
            webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            host.addSubview(webView)
            work = Task { [weak self, weak session, weak host] in
                // Up to twelve seconds for the page to arrive, then a moment to paint.
                for _ in 0..<48 {
                    try? await Task.sleep(for: .milliseconds(250))
                    guard !Task.isCancelled, let view = session?.webView, view.superview === host else { return }
                    if !view.isLoading, view.estimatedProgress >= 1, view.url != nil { break }
                }
                try? await Task.sleep(for: .milliseconds(700))
                guard !Task.isCancelled, let session, session.webView?.superview === host else { return }
                session.captureSwitcherSnapshot()
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled else { return }
                if let host { self?.finish(host: host) }
                onDone()
            }
        }

        /// Puts the page away, unless it has since been chosen and is on screen.
        func finish(host: UIView) {
            work?.cancel()
            work = nil
            guard let session else { return }
            self.session = nil
            guard let webView = session.webView, webView.superview === host else { return }
            webView.removeFromSuperview()
            if wasUnloaded, session.controller?.isVisibleInAnyWindow(session.itemID) != true {
                session.unload()
            }
        }
    }
}
