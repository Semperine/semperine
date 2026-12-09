// Licensed under GPL-3.0. See LICENSE.
//
//  PageZoom.swift
//  NookiOS
//
//  Zoom on the phone, kept per site. WKWebView's pageZoom draws nothing larger on iOS,
//  so the zoom is WebKit's own text size adjust, set on the page's root from the app's
//  script world. It scales the text and lets the page lay itself out again around it.
//  At 100% the page is left untouched.
//

import WebKit
import NookWeb

@MainActor
enum PageZoom {
    private static let key = "phone.textZoom"
    static let range: ClosedRange<Double> = 0.5...3

    /// The zoom kept for a site, 1 when none is.
    static func level(for host: String?) -> Double {
        guard let host, let saved = UserDefaults.standard.dictionary(forKey: key) as? [String: Double],
              let level = saved[host] else { return 1 }
        return min(max(level, range.lowerBound), range.upperBound)
    }

    /// Keeps a site's zoom; 100% forgets it.
    static func remember(_ level: Double, for host: String?) {
        guard let host else { return }
        var saved = UserDefaults.standard.dictionary(forKey: key) as? [String: Double] ?? [:]
        saved[host] = abs(level - 1) < 0.001 ? nil : level
        UserDefaults.standard.set(saved, forKey: key)
    }

    /// Sets the zoom on the page now, and again once its body exists if it is still loading.
    static func apply(_ level: Double, to webView: WKWebView?) {
        guard let webView else { return }
        let percent = Int((level * 100).rounded())
        let script = """
        (function (p) {
          function set() {
            [document.documentElement, document.body].forEach(function (e) {
              if (!e) return;
              ['-webkit-text-size-adjust', 'text-size-adjust'].forEach(function (k) {
                if (p === 100) { e.style.removeProperty(k); } else { e.style.setProperty(k, p + '%', 'important'); }
              });
            });
          }
          set();
          if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', set, { once: true });
        })(\(percent)); 0
        """
        webView.evaluateJavaScript(script, in: nil, in: .defaultClient) { _ in }
    }

    /// A page just committed: give it its site's zoom, if the site has one.
    static func restore(on session: PageSession) {
        let kept = level(for: session.url.host())
        guard abs(kept - 1) >= 0.001 else { return }
        apply(kept, to: session.webView)
    }
}
