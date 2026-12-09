// Licensed under GPL-3.0. See LICENSE.
//
//  Passwords.swift
//  NookiOS
//
//  Offers a password typed into a page to the Passwords app, as Safari does. A small script
//  in a content world of its own, out of the page's reach, notices a sign-in and hands the
//  name and password to `ASCredentialDataManager` (iOS 26.2), which asks the person and
//  saves to the password manager they chose in Settings. Nothing is kept here.
//
//  The system saves for any site only for an app with com.apple.developer.web-browser; until
//  Apple grants it, the call fails and nothing is shown. Private tabs never offer.
//

import AuthenticationServices
import OSLog
import UIKit
import WebKit

@MainActor
final class PasswordSaving: NSObject, WKScriptMessageHandler {
    static let shared = PasswordSaving()

    /// Settings' Offer to Save Passwords; on unless turned off.
    static let enabledKey = "phone.passwords.offerToSave"

    private static let handlerName = "semperinePasswords"
    private static let world = WKContentWorld.world(name: "SemperinePasswords")
    private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Semperine", category: "Passwords")

    /// The sign-in waiting to be offered. A click on the button and the form's submit both
    /// report it; the last within a moment wins.
    private var pending: (scope: URL, user: String, password: String, webView: WKWebView?)?
    private var pendingTask: Task<Void, Never>?
    /// What was offered last and when, as a hash, so one sign-in is not offered twice.
    private var lastOffered: (key: Int, at: Date)?

    private var isEnabled: Bool {
        UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
    }

    /// Adds the script and its handler to a page's configuration, before its web view exists.
    /// Pages in a store that is not kept on disk (private tabs) are left alone.
    func install(in configuration: WKWebViewConfiguration) {
        guard configuration.websiteDataStore.isPersistent else { return }
        let controller = configuration.userContentController
        controller.removeScriptMessageHandler(forName: Self.handlerName, contentWorld: Self.world)
        controller.add(self, contentWorld: Self.world, name: Self.handlerName)
        if !controller.userScripts.contains(where: { $0.source == Self.source }) {
            controller.addUserScript(WKUserScript(
                source: Self.source, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: Self.world))
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        // The top page only: an ad or other frame must not raise a save prompt of its own.
        guard message.world == Self.world, isEnabled, message.frameInfo.isMainFrame,
              let body = message.body as? [String: Any],
              let password = body["password"] as? String, !password.isEmpty,
              let webView = message.webView,
              webView.configuration.websiteDataStore.isPersistent
        else { return }

        // The frame's own origin, never an address the script reports.
        let origin = message.frameInfo.securityOrigin
        guard origin.protocol == "https" || origin.protocol == "http", !origin.host.isEmpty else { return }
        var parts = URLComponents()
        parts.scheme = origin.protocol
        parts.host = origin.host
        if origin.port != 0 { parts.port = origin.port }
        guard let scope = parts.url else { return }

        let user = (body["user"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        pending = (scope, user, password, webView)
        pendingTask?.cancel()
        pendingTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            await self?.offer()
        }
    }

    private func offer() async {
        guard let sign = pending else { return }
        pending = nil

        var hasher = Hasher()
        hasher.combine(sign.scope)
        hasher.combine(sign.user)
        hasher.combine(sign.password)
        let key = hasher.finalize()
        if let last = lastOffered, last.key == key, Date().timeIntervalSince(last.at) < 120 { return }
        lastOffered = (key, Date())

        guard #available(iOS 26.2, *) else { return }
        guard let scope = ASAutoFillURLScope(url: sign.scope),
              let window = sign.webView?.window
        else { return }
        let credential = ASPasswordCredential(user: sign.user, password: sign.password)
        do {
            try await ASCredentialDataManager().save(password: credential, for: scope, title: nil, anchor: window)
        } catch {
            log.notice("Passwords did not take the sign-in for \(sign.scope.host() ?? "?", privacy: .private(mask: .hash)): \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Runs in its own world: it reads the form as the person left it and posts only on a
    /// sign-in, a submit, a press of Return in a password field or a click on a button that
    /// signs in. A new password (sign-up, change) is preferred to the current one.
    private static let source = """
    (() => {
      if (window.__semperinePasswords) return;
      window.__semperinePasswords = true;
      const handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.semperinePasswords;
      if (!handler) return;
      const pick = (root) => {
        const filled = Array.from((root || document).querySelectorAll('input[type="password"]')).filter((i) => i.value);
        return filled.find((i) => /new-password/.test(i.autocomplete || '')) || filled[0];
      };
      const userFor = (field) => {
        const inputs = Array.from((field.form || document).querySelectorAll('input'));
        const named = inputs.find((i) => /\\busername\\b/.test(i.autocomplete || '') && i.value);
        if (named) return named.value;
        for (let n = inputs.indexOf(field) - 1; n >= 0; n--) {
          const type = (inputs[n].type || 'text').toLowerCase();
          if ((type === 'text' || type === 'email' || type === 'tel') && inputs[n].value) return inputs[n].value;
        }
        return '';
      };
      const send = (root) => {
        const field = pick(root);
        if (field) handler.postMessage({ user: userFor(field), password: field.value });
      };
      // Only what the person did: a page's own scripts can fake a submit or a click, and
      // must not be able to raise a save prompt with values of their choosing.
      document.addEventListener('submit', (e) => { if (e.isTrusted) send(e.target); }, true);
      document.addEventListener('keydown', (e) => {
        const t = e.target;
        if (e.isTrusted && e.key === 'Enter' && t && t.type === 'password') send(t.form || document);
      }, true);
      document.addEventListener('click', (e) => {
        if (!e.isTrusted) return;
        const b = e.target && e.target.closest ? e.target.closest('button, input[type="submit"], [role="button"]') : null;
        if (!b) return;
        const words = (b.textContent || b.value || '').trim();
        const signsIn = b.type === 'submit' || /\\b(log|sign)\\s?(in|on|up)\\b|continue|next|submit|create/i.test(words);
        if (signsIn) send(b.form || b.closest('form') || document);
      }, true);
    })();
    """
}
