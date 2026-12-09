// Licensed under GPL-3.0. See LICENSE.
//
//  PageLoadError.swift
//  Nook
//
//  A main-frame load that failed before anything committed, or a page whose web process gave
//  out, sorted for Nook's error page.
//

import Foundation

public struct PageLoadError: Equatable {
    public enum Kind: Equatable {
        case offline, hostNotFound, noAnswer, certificate, other
        /// The page's web process quit again and again, so Nook stopped reloading it.
        case crashed
        /// The page's web process has stopped answering.
        case unresponsive
    }

    public let url: URL
    public let kind: Kind
    public let message: String

    /// A page that stopped working after it loaded. There is no error to describe, so no message.
    public init(url: URL, kind: Kind) {
        self.url = url
        self.kind = kind
        message = ""
    }

    /// Nil for failures that get no error page: cancelled loads, downloads and ad-blocked pages.
    public init?(error: Error, attempted: URL) {
        let error = error as NSError
        if error.domain == "WebKitErrorDomain", error.code == 102 || error.code == 104 { return nil }
        if error.domain == NSURLErrorDomain, error.code == NSURLErrorCancelled { return nil }

        url = error.userInfo[NSURLErrorFailingURLErrorKey] as? URL ?? attempted
        message = error.localizedDescription
        guard error.domain == NSURLErrorDomain else { kind = .other; return }
        switch error.code {
        case NSURLErrorNotConnectedToInternet, NSURLErrorInternationalRoamingOff, NSURLErrorDataNotAllowed:
            kind = .offline
        case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed:
            kind = .hostNotFound
        case NSURLErrorTimedOut, NSURLErrorCannotConnectToHost, NSURLErrorNetworkConnectionLost:
            kind = .noAnswer
        case NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateHasBadDate, NSURLErrorServerCertificateUntrusted,
             NSURLErrorServerCertificateHasUnknownRoot, NSURLErrorServerCertificateNotYetValid:
            kind = .certificate
        default:
            kind = .other
        }
    }
}
