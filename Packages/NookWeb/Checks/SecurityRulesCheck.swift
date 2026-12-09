// Licensed under GPL-3.0. See LICENSE.
//
//  SecurityRulesCheck.swift
//  Nook
//
//  The origin decisions behind links, capture grants, location, pop-ups, leaving a page, password
//  prompts and downloads:
//
//    swiftc Packages/NookWeb/Sources/NookWeb/SecurityRules.swift \
//           Packages/NookWeb/Checks/SecurityRulesCheck.swift -o /tmp/security-rules && /tmp/security-rules
//

import Foundation

@main
struct SecurityRulesCheck {
    static func main() {
        // Links
        for good in ["https://example.com", "http://example.com/a", "HTTPS://EXAMPLE.COM"] {
            precondition(SecurityRules.isWebLink(URL(string: good)), "should open: \(good)")
        }
        for bad in ["file:///etc/passwd", "javascript:alert(1)", "data:text/html,x", "blob:https://example.com/1",
                    "x-apple.systempreferences:", "ftp://example.com", "about:blank", "webkit-extension://abc/x",
                    "httpx://example.com", ""] {
            precondition(!SecurityRules.isWebLink(URL(string: bad)), "should not open: \(bad)")
        }
        precondition(!SecurityRules.isWebLink(nil))

        // Location
        func location(_ scheme: String, _ host: String, _ port: Int = 0, main: Bool = true, page: String? = nil,
                      stored: Bool? = nil, answered: Bool? = nil, canPrompt: Bool = true) -> SecurityRules.LocationDecision {
            SecurityRules.locationDecision(
                originScheme: scheme, originHost: host, originPort: port, isMainFrame: main, pageHost: page ?? host,
                stored: stored, answeredThisPage: answered, canPrompt: canPrompt)
        }
        precondition(location("https", "example.com") == .ask)
        precondition(location("HTTPS", "Example.com", 8443) == .ask)
        precondition(location("http", "example.com") == .deny, "plain http never gets a location")
        precondition(location("http", "example.com", stored: true) == .deny)
        precondition(location("http", "127.0.0.1", 8791) == .ask, "loopback may ask")
        precondition(location("http", "localhost.evil.com") == .deny)
        precondition(location("file", "") == .deny)
        precondition(location("https", "") == .deny)
        precondition(location("webkit-extension", "abc") == .deny)
        precondition(location("https", "ads.example", main: false, page: "news.example") == .deny, "framed third party")
        precondition(location("https", "ads.example", main: false, page: "news.example", stored: true) == .deny)
        precondition(location("https", "example.com", main: false, page: "EXAMPLE.com") == .ask, "the site's own frame")
        precondition(location("https", "example.com", stored: false) == .deny)
        precondition(location("https", "example.com", stored: false, answered: true) == .deny, "Block beats this page's yes")
        precondition(location("https", "example.com", stored: true) == .grant)
        precondition(location("https", "example.com", stored: true, canPrompt: false) == .grant)
        precondition(location("https", "example.com", 8443, stored: true) == .ask, "Allow is for the standard port")
        precondition(location("http", "localhost", stored: true) == .ask)
        precondition(location("https", "example.com", answered: true) == .grant)
        precondition(location("https", "example.com", answered: false) == .deny, "no second prompt on one page")
        precondition(location("https", "example.com", canPrompt: false) == .deny, "nobody to ask is a no")
        precondition(SecurityRules.locationAnswerMayBeStored(originScheme: "https", originPort: 0, isPrivate: false))
        precondition(SecurityRules.locationAnswerMayBeStored(originScheme: "https", originPort: 443, isPrivate: false))
        precondition(!SecurityRules.locationAnswerMayBeStored(originScheme: "https", originPort: 0, isPrivate: true))
        precondition(!SecurityRules.locationAnswerMayBeStored(originScheme: "http", originPort: 0, isPrivate: false))
        precondition(!SecurityRules.locationAnswerMayBeStored(originScheme: "https", originPort: 8443, isPrivate: false))

        // Stored camera and microphone grants
        func grant(_ scheme: String, _ host: String, _ port: Int, main: Bool, page: String?) -> Bool {
            SecurityRules.storedCaptureGrantApplies(originScheme: scheme, originHost: host, originPort: port,
                                                   isMainFrame: main, pageHost: page)
        }
        precondition(grant("https", "meet.example", 0, main: true, page: "meet.example"))
        precondition(grant("https", "meet.example", 443, main: true, page: "meet.example"))
        precondition(grant("https", "meet.example", 0, main: false, page: "MEET.example"), "same-site frame")
        precondition(!grant("https", "meet.example", 0, main: false, page: "evil.example"), "framed by another site")
        precondition(!grant("https", "meet.example", 0, main: false, page: nil))
        precondition(!grant("https", "meet.example", 0, main: false, page: "meet.example.evil.example"))
        precondition(!grant("http", "meet.example", 0, main: true, page: "meet.example"), "http never")
        precondition(!grant("https", "meet.example", 8443, main: true, page: "meet.example"), "other port")
        precondition(!grant("https", "", 0, main: true, page: ""))
        precondition(!grant("file", "", 0, main: true, page: nil))

        // Pop-up windows
        func popups(_ page: String?, allow: Bool = true) -> Bool {
            SecurityRules.storedPopupAllowApplies(pageURL: page.flatMap(URL.init(string:)), storedAllow: allow)
        }
        precondition(popups("https://example.com/a"))
        precondition(popups("HTTPS://Example.com:443/"))
        precondition(!popups("https://example.com/a", allow: false), "no stored Allow, no pop-ups")
        precondition(!popups("http://example.com/"), "http never")
        precondition(!popups("https://example.com:8443/"), "other port")
        precondition(!popups("http://localhost:3000/"))
        precondition(!popups("file:///Users/x/a.html"))
        precondition(!popups("about:blank"))
        precondition(!popups("data:text/html,x"))
        precondition(!popups("webkit-extension://abc/page.html"))
        precondition(!popups(nil))

        // Leaving a page with unsaved work
        func asks(canPrompt: Bool = true, suppressed: Bool = false, sinceStay: TimeInterval? = nil) -> Bool {
            SecurityRules.asksBeforeLeavingPage(canPrompt: canPrompt, dialogsSuppressed: suppressed, secondsSinceStay: sinceStay)
        }
        precondition(asks())
        precondition(asks(sinceStay: 30))
        precondition(!asks(canPrompt: false), "nobody to ask means leave")
        precondition(!asks(suppressed: true), "silenced dialogs cannot hold the page")
        precondition(!asks(sinceStay: 0.2), "a reload loop is not asked about twice")

        // Password challenges
        func from(_ scheme: String?, _ host: String, _ port: Int, _ page: String?) -> Bool {
            SecurityRules.challenge(scheme: scheme, host: host, port: port, isFromPageAt: page.flatMap(URL.init(string:)))
        }
        precondition(from("https", "nas.example", 443, "https://nas.example/login"))
        precondition(from("https", "nas.example", 0, "https://NAS.example/"))
        precondition(from("http", "nas.example", 8080, "http://nas.example:8080/x"))
        precondition(!from("http", "nas.example", 8080, "https://nas.example/"), "scheme and port differ")
        precondition(!from("https", "nas.example", 8443, "https://nas.example/"), "port differs")
        precondition(!from("https", "ads.example", 443, "https://nas.example/"), "another host")
        precondition(!from("https", "nas.example", 443, "https://nas.example.evil.example/"))
        precondition(!from(nil, "nas.example", 443, "https://nas.example/"))
        precondition(!from("https", "nas.example", 443, nil))
        precondition(!from("https", "", 443, "file:///Users/x/a.html"))

        // Downloads
        precondition(SecurityRules.isClickedNavigation(userInitiated: true, isLinkOrForm: true))
        precondition(!SecurityRules.isClickedNavigation(userInitiated: true, isLinkOrForm: false), "scripted location change")
        precondition(!SecurityRules.isClickedNavigation(userInitiated: false, isLinkOrForm: true), "script-clicked link")

        print("SecurityRulesCheck passed")
    }
}
