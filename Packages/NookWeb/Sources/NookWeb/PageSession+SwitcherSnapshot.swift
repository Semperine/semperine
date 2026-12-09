// Licensed under GPL-3.0. See LICENSE.
//
//  PageSession+SwitcherSnapshot.swift
//  NookWeb
//
//  The picture the Control-Tab switcher shows for a tab: taken as the window moves off it, while
//  the page is still on screen and drawn, at thumbnail size so it costs little to keep.
//

import WebKit

/// Set by the system's memory-pressure events; capture pauses for a minute after one.
@MainActor private enum SwitcherPressure {
    static var last: Date?
    static let source: DispatchSourceMemoryPressure = {
        let s = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        s.setEventHandler { MainActor.assumeIsolated { last = Date() } }
        s.resume()
        return s
    }()
    static var isUnderPressure: Bool {
        _ = source
        return last.map { Date().timeIntervalSince($0) < 60 } ?? false
    }
}

extension PageSession {
    private static let switcherSnapshotWidth: CGFloat = 400

    /// Told of each picture a saved page takes, for an app that keeps them. Never called
    /// for a private page.
    @MainActor public static var onSwitcherSnapshot: ((UUID, PlatformImage) -> Void)?

    /// Also called by the phone as its tab cards open, for the page still on screen.
    public func captureSwitcherSnapshot() {
        guard !SwitcherPressure.isUnderPressure, let webView, webView.window != nil, webView.bounds.width > 0 else { return }
        let configuration = WKSnapshotConfiguration()
        configuration.snapshotWidth = NSNumber(value: Double(Self.switcherSnapshotWidth))
        configuration.afterScreenUpdates = false
        webView.takeSnapshot(with: configuration) { [weak self] image, _ in
            // A picture that arrives after the page unloaded would pin its memory again.
            guard let self, let image, self.primaryWebView != nil else { return }
            self.switcherSnapshot = image
            if !self.isPrivate { Self.onSwitcherSnapshot?(self.itemID, image) }
        }
    }
}
