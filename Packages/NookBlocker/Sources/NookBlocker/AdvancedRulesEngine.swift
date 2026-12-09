// Licensed under GPL-3.0. See LICENSE.
//
//  AdvancedRulesEngine.swift
//  Nook
//
//  Answers, per frame URL, which cosmetic filter rules apply that a compiled
//  WKContentRuleList cannot express, chiefly procedural filters. Lookup is done
//  by BlockerEngine over adblock-rust (MPL-2.0). The rules are applied in-page
//  by nook-cosmetic.js, which is Nook's own script and needs no build step.
//
//  Plain cosmetic filters do not come through here: the converter turns them
//  into css-display-none entries in the compiled rule list.
//
//  Foundation + WebKit only; nothing here is AppKit-specific.
//

import Foundation
import WebKit
import OSLog

private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Nook", category: "AdvancedRules")

@MainActor
public final class AdvancedRulesEngine {

    /// Prefix on every user script Nook's content blocker owns.
    static let scriptMarker = "// Nook Content Blocker\n"
    /// Prefix on the per-navigation main-frame configuration script.
    static let configScriptMarker = "// Nook Content Blocker Config\n"
    /// WKScriptMessageHandlerWithReply name the runtime uses for subframe lookups.
    public static let messageHandlerName = "nookAdvancedBlocking"
    /// Where the cosmetic runtime, its configuration and its message handler live. It shares the
    /// page's DOM, so the stylesheets still apply, and nothing of it is visible to the page's own
    /// scripts, which could otherwise tell this browser apart by its globals and handler name.
    public static let world = WKContentWorld.world(name: "NookBlocker")

    /// One adblock-rust engine, shared by cosmetic lookup and the dev MCP
    /// check_urls tool. Actor-isolated because the engine pointer is Send but
    /// not Sync.
    public let engine = BlockerEngine()

    // MARK: - Build

    /// Build (or rebuild) the lookup engine from the raw filter rules.
    /// adblock-rust parses filter syntax directly, so there is no intermediate
    /// "advanced rules text" of the kind SafariConverterLib produced. The parsed
    /// engine itself is saved and restored by `BlockerEngine`.
    func build(sources: [FilterListManager.Source]) async {
        await engine.build(sources: sources)
    }

    // MARK: - Lookup

    /// JSON-ready configuration for a frame, or nil when nothing applies.
    /// `topUrl` is the top-level document URL; pass nil for the main frame.
    func configuration(for pageUrl: URL, topUrl: URL?) -> [String: Any]? {
        engine.configuration(for: pageUrl, topUrl: topUrl)
    }

    /// What the engine applies to a page beyond the compiled rule lists, for the DevPanel's Blocker tab:
    /// procedural selectors as text, and the scriptlet code.
    public func pageRules(for pageUrl: URL) -> (procedural: [String], scriptlets: String) {
        let config = engine.configuration(for: pageUrl, topUrl: nil) ?? [:]
        let procedural = (config["extendedCss"] as? [[String: Any]] ?? []).map { entry -> String in
            guard let data = try? JSONSerialization.data(withJSONObject: entry, options: [.sortedKeys]) else { return "" }
            return String(decoding: data, as: UTF8.self)
        }
        return (procedural, config["scriptlets"] as? String ?? "")
    }

    /// The main frame's per-page scripts, both before the page's own: the cosmetic configuration,
    /// in the blocker's world for nook-cosmetic.js, and, when the page has any, its scriptlets and
    /// its stealth redirect table, in the page's world because they patch fetch, XHR and Object
    /// as the page will see them. The page-world script keeps everything in closures: it sets
    /// nothing on window. Always at least the configuration (`null` when nothing applies, so the
    /// runtime skips its async lookup). `boostCSS` is the page's Boost stylesheet, carried here
    /// so it applies before first paint.
    func configUserScripts(for pageUrl: URL, boostCSS: String = "") -> [WKUserScript] {
        var json = "null"
        var scriptlets: String?
        var configuration = configuration(for: pageUrl, topUrl: nil)
        if !boostCSS.isEmpty { configuration = (configuration ?? [:]).merging(["boostCSS": boostCSS]) { $1 } }
        if var conf = configuration {
            // Carried in the page-world script, not the config object: it is code, not data.
            scriptlets = conf.removeValue(forKey: "scriptlets") as? String
            if let data = try? JSONSerialization.data(withJSONObject: conf),
               let text = String(data: data, encoding: .utf8) {
                json = text
            }
        }
        var scripts = [WKUserScript(
            source: Self.configScriptMarker + "window.__nookCosmeticConfig = \(json);",
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true,
            in: Self.world
        )]

        var page = ""
        if let scriptlets, !scriptlets.isEmpty {
            // uBO's library reads a `scriptletGlobals` object its own injector defines; without it
            // prevent-xhr and each page's first scriptlet throw. The function keeps helpers off
            // `window`. The crate already wraps each call in its own try/catch.
            page += "try{(function(){const scriptletGlobals={};\n\(scriptlets)\n})()}catch(e){}\n"
        }
        let applicable = Self.redirects(for: pageUrl)
        if !applicable.isEmpty, let stealth = Self.stealthRuntime,
           let data = try? JSONSerialization.data(withJSONObject: applicable),
           let table = String(data: data, encoding: .utf8) {
            // nook-stealth-redirects.js is a function expression; the table is its argument.
            page += "try{\(stealth)(\(table));}catch(e){}\n"
        }
        if !page.isEmpty {
            scripts.append(WKUserScript(
                source: Self.configScriptMarker + page,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true,
                in: .page
            ))
        }
        return scripts
    }

    /// The stealth redirect runtime, read once.
    private static let stealthRuntime: String? = {
        guard let source = bundledSource("nook-stealth-redirects") else {
            log.error("nook-stealth-redirects.js missing from bundle; stealth redirects disabled")
            return nil
        }
        return source.trimmingCharacters(in: .whitespacesAndNewlines)
    }()

    // MARK: - Redirect table

    /// One entry of `redirects.json`: a `$redirect=` rule reduced to a regex, the
    /// resource that answers it, and the scoping the rule carried.
    private struct RedirectRule: Decodable {
        let p: String
        let r: String
        let d: [String]?
        let x: [String]?
        let t: [String]?
    }

    private struct RedirectTable: Decodable {
        let rules: [RedirectRule]
        let bodies: [String: String]
    }

    /// Generated by scripts/build-redirects.mjs. Read once; most of it never
    /// applies to any given page.
    private static let redirectTable: RedirectTable? = {
        guard let url = Bundle.module.url(forResource: "redirects", withExtension: "json", subdirectory: "Bundled"),
              let data = try? Data(contentsOf: url),
              let table = try? JSONDecoder().decode(RedirectTable.self, from: data)
        else {
            log.error("redirects.json missing or malformed; blocked ad scripts will fail loudly")
            return nil
        }
        return table
    }()

    /// A `domain=` entry matches a host and its subdomains, the way the filter
    /// syntax means it. `example.*` is uBO's shorthand for the regional variants.
    private static func hostMatches(_ host: String, _ entry: String) -> Bool {
        if entry.hasSuffix(".*") {
            let stem = String(entry.dropLast(2))
            return host == stem || host.hasSuffix("." + stem) || host.hasPrefix(stem + ".")
                || host.contains("." + stem + ".")
        }
        return host == entry || host.hasSuffix("." + entry)
    }

    /// The rules that can fire on this page, as `rules: [[regex, resource, types]]`
    /// plus each named resource's body once. Most of the 900-odd rules are
    /// domain-scoped, so a page usually gets the global ones and no more.
    static func redirects(for pageUrl: URL) -> [String: Any] {
        guard let table = redirectTable, let host = pageUrl.host?.lowercased() else { return [:] }
        var rules: [[Any]] = []
        var bodies: [String: String] = [:]
        for rule in table.rules {
            if let excluded = rule.x, excluded.contains(where: { hostMatches(host, $0) }) { continue }
            if let domains = rule.d, !domains.contains(where: { hostMatches(host, $0) }) { continue }
            guard let body = table.bodies[rule.r] else { continue }
            rules.append([rule.p, rule.r, rule.t ?? []])
            bodies[rule.r] = body
        }
        return rules.isEmpty ? [:] : ["rules": rules, "bodies": bodies]
    }

    // MARK: - Static scripts (identical for every webview)

    /// The AdGuard runtime (all frames) plus host-guarded site-specific blockers (main frame).
    static let staticUserScripts: [WKUserScript] = {
        var scripts: [WKUserScript] = []

        // In the blocker's world: it only reads its configuration and writes stylesheets.
        // The stealth redirects ride in the main frame's per-page script (`configUserScripts`).
        if let runtime = bundledSource("nook-cosmetic") {
            scripts.append(WKUserScript(source: scriptMarker + runtime, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: world))
        } else {
            log.error("nook-cosmetic.js missing from bundle; cosmetic filtering disabled")
        }
        let siteScripts: [(resource: String, hostPattern: String, setup: String)] = [
            // The feed pruners patch JSON.parse, so they must run before the page's own scripts.
            // facebook-feed-prune is shared with FacebookTweaks; this copy turns on its ad flag.
            ("facebook-feed-prune", #"(^|\.)facebook\.com$"#,
             "(window.__nookFBFilter = window.__nookFBFilter || {}).ads = true;"),
            ("facebook-sponsored-blocker", #"(^|\.)facebook\.com$"#, ""),
            ("instagram-feed-prune", #"(^|\.)instagram\.com$"#, ""),
            ("instagram-sponsored-blocker", #"(^|\.)instagram\.com$"#, ""),
            // Patches JSON.parse like the pruners, pointing t.co links at their destination.
            ("x-direct-links", #"(^|\.)(twitter\.com|x\.com)$"#, ""),
            ("twitter-ad-blocker", #"(^|\.)(twitter\.com|x\.com)$"#, ""),
        ]
        for entry in siteScripts {
            guard let source = bundledSource(entry.resource) else {
                log.warning("Site script missing from bundle: \(entry.resource, privacy: .public)")
                continue
            }
            let guarded = "\(scriptMarker)(function(){ if (!/\(entry.hostPattern)/.test(location.hostname)) return;\n\(entry.setup)\n\(source)\n})();"
            scripts.append(WKUserScript(source: guarded, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        return scripts
    }()

    /// Source of a script shipped inside NookBlocker's resource bundle.
    /// Public because FacebookTweaks shares facebook-feed-prune.js with the blocker.
    public nonisolated static func bundledSource(_ name: String) -> String? {
        guard let url = Bundle.module.url(forResource: name, withExtension: "js", subdirectory: "Bundled") else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }
}
