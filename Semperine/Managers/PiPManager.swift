// Licensed under GPL-3.0. See LICENSE.
//
//  PiPManager.swift
//  Nook
//
//  Picture-in-Picture implementation using WebKit APIs.
//  Supports web video PiP via standard WebKit presentation mode APIs.
//

import Foundation
import AppKit
import WebKit
import NookWeb

@MainActor
final class PiPManager: NSObject {
    static let shared = PiPManager()

    /// Pages whose system picture-in-picture Nook started on a tab switch, so coming back to the
    /// tab can end it.
    private var automaticItems: Set<UUID> = []

    private override init() {
        super.init()
    }

    /// Feeds play whatever scrolls past. Facebook serves long videos under /reel/ too, so its
    /// reels are told apart by the page script's portrait check.
    static func allowsAutomatic(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return true }
        func on(_ domain: String) -> Bool { host == domain || host.hasSuffix("." + domain) }
        if on("instagram.com") || on("tiktok.com") { return false }
        return !(on("youtube.com") && url.path.lowercased().hasPrefix("/shorts"))
    }

    /// Picks the video a person is watching: in system PiP, then playing, audible, largest.
    /// Runs in the page's world.
    static let pickerScript = """
    const nookPlaying = v => !v.paused && !v.ended && v.readyState >= 2;
    // Feed autoplay, shorts and reels: nobody chose to watch these.
    const nookRefusesAutomatic = v => !nookPlaying(v) || v.muted || v.volume === 0 || v.loop
        || v.videoHeight > v.videoWidth;
    function nookPickVideo() {
        const playing = nookPlaying;
        const area = v => { const r = v.getBoundingClientRect(); return r.width * r.height; };
        const found = [...document.querySelectorAll('video')];
        if (!found.some(playing)) {
            // Some players keep the video in an open shadow root.
            const roots = [document];
            while (roots.length) {
                for (const el of roots.pop().querySelectorAll('*')) {
                    if (!el.shadowRoot) continue;
                    roots.push(el.shadowRoot);
                    found.push(...el.shadowRoot.querySelectorAll('video'));
                }
            }
        }
        const score = v => (v.webkitPresentationMode === 'picture-in-picture' ? 8 : 0)
            + (playing(v) ? 4 : 0) + (!v.muted && v.volume > 0 ? 2 : 0);
        return found.filter(v => area(v) > 1 || v.webkitPresentationMode === 'picture-in-picture')
            .sort((a, b) => score(b) - score(a) || area(b) - area(a))[0] || null;
    }
    """

    // MARK: - Web Video PiP

    /// Toggles picture-in-picture for the page's video, deciding from the video's own state.
    /// Only a displayed page has a view, so this never creates one.
    func requestPiP(for session: PageSession, webView: WKWebView? = nil) {
        guard let webView = webView ?? session.assignedWebView else { return }
        automaticItems.remove(session.itemID)
        webView.evaluateJavaScript(Self.presentationScript(nil))
    }

    /// `hasPiPActive` follows WebKit's own events (`pipStateChange`), not this request, since
    /// WebKit can decline it.
    func setPiP(_ on: Bool, for session: PageSession, webView: WKWebView? = nil) {
        guard let webView = webView ?? session.assignedWebView else { return }
        if !on { automaticItems.remove(session.itemID) }
        webView.evaluateJavaScript(Self.presentationScript(on))
    }

    /// Entered for the user, so `leaveAutomatic` can undo it when they come back. `screened`
    /// applies the rules that keep feed autoplay and reels out.
    func enterAutomatically(_ session: PageSession, webView: WKWebView, screened: Bool) {
        automaticItems.insert(session.itemID)
        webView.evaluateJavaScript(Self.presentationScript(true, screened: screened))
    }

    func leaveAutomatic(_ session: PageSession) {
        guard automaticItems.contains(session.itemID) else { return }
        setPiP(false, for: session)
    }

    /// `on` nil toggles.
    static func presentationScript(_ on: Bool?, screened: Bool = false) -> String {
        let mode = on.map { $0 ? "'picture-in-picture'" : "'inline'" }
            ?? "(v.webkitPresentationMode === 'picture-in-picture' ? 'inline' : 'picture-in-picture')"
        return """
        (function() {
            \(pickerScript)
            const v = nookPickVideo();
            if (!v || v.disablePictureInPicture || typeof v.webkitSetPresentationMode !== 'function'
                || !v.webkitSupportsPresentationMode('picture-in-picture')) return false;
            \(screened ? "if (nookRefusesAutomatic(v)) return false;" : "")
            v.webkitSetPresentationMode(\(mode));
            return true;
        })();
        """
    }
}
