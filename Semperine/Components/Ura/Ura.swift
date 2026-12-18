// Licensed under GPL-3.0. See LICENSE.
//
//  Ura.swift
//  Semperine
//
//  Ura, built in (owner, 2026-12-15: "Maybe we actually just make it part of the browser"):
//  the owner's own extension that says what a site is built on and what type it sets, with
//  hover to read any text's face and measurements. Shift-Command-U opens and closes it on
//  the page in front; Escape closes it.
//
//  The scripts are Ura's own (Semperine/Ura), changed only where they fetched their CSS and
//  faces. The panel and its stand-in for the extension API run in Ura's own content world,
//  so a page's scripts never see them; only the probe runs in the page's world, because it
//  reads the page's own globals, and only when asked. Nothing leaves the Mac: the logos,
//  faces and stylesheet are in the app, and the headers are the ones the page came with.
//  `scripts/ura-assets.py` rebuilds the assets from an Ura folder.
//

import AppKit
import NookWeb
import WebKit

@MainActor
final class Ura: NSObject {
    static let shared = Ura()

    private static let world = WKContentWorld.world(name: "NookUra")
    private static let handlerName = "nookUra"

    /// Opens the panel on `webView`'s page, or closes it. Pages that aren't the web get a beep.
    func toggle(in webView: WKWebView) {
        guard let scheme = webView.url?.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let script = Self.panelScript
        else { return NSSound.beep() }
        let controller = webView.configuration.userContentController
        controller.removeScriptMessageHandler(forName: Self.handlerName, contentWorld: Self.world)
        controller.addScriptMessageHandler(self, contentWorld: Self.world, name: Self.handlerName)
        // Once the panel is on the page, toggling it is all that is left to do.
        webView.evaluateJavaScript("globalThis.__uraPanel ? (globalThis.__uraPanel.toggle(), true) : false",
                                   in: nil, in: Self.world) { result in
            if case .success(let value) = result, value as? Bool == true { return }
            webView.evaluateJavaScript(script, in: nil, in: Self.world) { _ in }
        }
    }

    // MARK: - Scripts

    private static func resource(_ name: String, _ ext: String) -> String? {
        Bundle.main.url(forResource: name, withExtension: ext).flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }

    /// The probe, as the body of an async function in the page's world: it declares
    /// `uraCollect` inside that function, so it leaves nothing behind on the page.
    private static let probe: String? = resource("ura-detect", "js").map { $0 + "\nreturn uraCollect();" }

    /// The extension API Ura's panel calls, then its logo lookup and the panel itself.
    private static let panelScript: String? = {
        guard let assets = resource("ura-assets", "json"), let headers = resource("ura-headers", "js"),
              let brands = resource("ura-brands", "js"), let panel = resource("ura-panel", "js")
        else { return nil }
        return """
        (() => {
          if (globalThis.browser) return;
          const assets = \(assets);
        \(headers)
          const bytes = (b64) => Uint8Array.from(atob(b64), (c) => c.charCodeAt(0)).buffer;
          globalThis.browser = { runtime: {
            css: assets.css,
            fontData: (w) => bytes(assets.fonts[String(w)]),
            getURL: (path) => assets.images[path] || '',
            sendMessage: async (msg) => {
              if (!msg || msg.type !== 'ura:scan') return undefined;
              const r = await window.webkit.messageHandlers.\(handlerName).postMessage('scan');
              const data = r && r.data;
              if (!data || !Array.isArray(data.tech)) return { error: 'The page returned nothing. Reload and try again.' };
              const byName = new Map(data.tech.map((t) => [t.name, t]));
              for (const t of techFromHeaders(r.meta && r.meta.headers)) {
                if (byName.has(t.name)) byName.get(t.name).fromHeaders = true;
                else byName.set(t.name, t);
              }
              data.tech = [...byName.values()];
              data.meta = r.meta || null;
              return data;
            },
          } };
        })();
        \(brands)
        \(panel)
        """
    }()
}

// MARK: - Scan

extension Ura: WKScriptMessageHandlerWithReply {
    /// The panel's one question: run the probe in the page's world and send back what it
    /// found with the main response's headers. Only the main frame, in Ura's world, asks.
    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage,
        replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void
    ) {
        guard message.world == Self.world, message.frameInfo.isMainFrame,
              message.body as? String == "scan", let webView = message.webView, let probe = Self.probe
        else { return replyHandler(nil, "Ura can't read this page.") }
        let response = (webView as? FocusableWKWebView)?.owningSession?.mainResponse
        Task { @MainActor in
            do {
                let data = try await webView.callAsyncJavaScript(probe, contentWorld: .page)
                let meta: Any = response.map { ["url": $0.url, "status": $0.status, "headers": $0.headers] as [String: Any] } ?? NSNull()
                replyHandler(["data": data ?? NSNull(), "meta": meta], nil)
            } catch {
                replyHandler(nil, "Ura can't read this page.")
            }
        }
    }
}
