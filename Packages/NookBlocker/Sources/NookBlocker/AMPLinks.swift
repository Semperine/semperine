// Licensed under GPL-3.0. See LICENSE.
//
//  AMPLinks.swift
//  NookBlocker
//
//  De-AMP, after Brave and DuckDuckGo: a link to Google's or Bing's AMP viewer, or to the AMP
//  cache, goes to the publisher's own page instead, so the article is read on its own site and
//  not served and watched by the search engine. Only the address is read; nothing is fetched.
//  An AMP page a publisher serves from its own site (example.com/amp/...) is left alone: telling
//  it apart needs the page's canonical link, which only the page itself carries.
//

import Foundation

enum AMPLinks {
    /// The publisher's page an AMP viewer or cache address stands for, or nil when `url` is not one.
    ///
    /// - `https://www.google.com/amp/s/example.com/story` (any Google country domain), and
    ///   `https://www.bing.com/amp/s/example.com/story`: `s/` means https, its absence http.
    /// - `https://example-com.cdn.ampproject.org/c/s/example.com/story`, also `/v/`, `/wp/`, `/i/`.
    ///   The cache's own `amp_*` and `usqp` parameters are dropped.
    static func publisherURL(for url: URL) -> URL? {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = url.host?.lowercased() else { return nil }
        let path = url.path(percentEncoded: true)
        let rest: Substring
        if isSearchEngine(host), path.hasPrefix("/amp/") {
            rest = path.dropFirst("/amp/".count)
        } else if host.hasSuffix(".cdn.ampproject.org"),
                  let kind = ["/c/", "/v/", "/wp/", "/i/"].first(where: path.hasPrefix) {
            rest = path.dropFirst(kind.count)
        } else {
            return nil
        }
        let secure = rest.hasPrefix("s/")
        let address = secure ? rest.dropFirst(2) : rest
        // The publisher's host must come first, and be a real one.
        let publisher = address[..<(address.firstIndex(of: "/") ?? address.endIndex)]
        guard publisher.contains("."), !publisher.contains("@") else { return nil }

        guard var components = URLComponents(string: (secure ? "https://" : "http://") + address) else { return nil }
        let items = (url.query(percentEncoded: true).flatMap { URLComponents(string: "?" + $0)?.percentEncodedQueryItems } ?? [])
            .filter { !$0.name.hasPrefix("amp_") && $0.name != "usqp" && $0.name != "amp" }
        components.percentEncodedQueryItems = items.isEmpty ? nil : items
        components.percentEncodedFragment = url.fragment(percentEncoded: true)
        guard let target = components.url, let targetHost = target.host?.lowercased(),
              targetHost != host, !targetHost.hasSuffix(".cdn.ampproject.org") else { return nil }
        return target
    }

    /// www.google.com, google.co.uk, www.google.com.au, www.bing.com.
    private static func isSearchEngine(_ host: String) -> Bool {
        let bare = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        if bare == "bing.com" { return true }
        guard bare.hasPrefix("google.") else { return false }
        let tld = bare.dropFirst("google.".count)
        return !tld.isEmpty && tld.split(separator: ".").allSatisfy { $0.count <= 3 && $0.allSatisfy(\.isLetter) }
    }
}
