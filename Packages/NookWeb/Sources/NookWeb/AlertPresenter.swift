// Licensed under GPL-3.0. See LICENSE.
//
//  AlertPresenter.swift
//  NookWeb
//
//  The native panels a page can ask for. Each is presented over the window showing `webView`.
//

import UniformTypeIdentifiers
import WebKit

@MainActor
public protocol AlertPresenter: AnyObject {
    // `host` is the frame that asked, so an iframe cannot speak as the page embedding it. A
    // non-nil `onSuppress` means offer "no more dialogs" and call it, before `completion`, if
    // the user takes it.
    func presentAlert(
        message: String, host: String, over webView: WKWebView,
        onSuppress: (() -> Void)?, completion: @escaping () -> Void)
    func presentConfirm(
        message: String, host: String, over webView: WKWebView,
        onSuppress: (() -> Void)?, completion: @escaping (Bool) -> Void)
    func presentPrompt(
        prompt: String, defaultText: String?, host: String, over webView: WKWebView,
        onSuppress: (() -> Void)?, completion: @escaping (String?) -> Void)
    func presentOpenPanel(
        allowsMultipleSelection: Bool, allowsDirectories: Bool, over webView: WKWebView,
        completion: @escaping ([URL]?) -> Void)
    /// The same panel limited to the types the page's file input accepts. Empty means any file.
    func presentOpenPanel(
        allowsMultipleSelection: Bool, allowsDirectories: Bool, allowedContentTypes: [UTType], over webView: WKWebView,
        completion: @escaping ([URL]?) -> Void)
    /// A question Nook asks about a page, in Nook's voice rather than as the page speaking.
    func presentQuestion(
        _ question: String, detail: String, allowTitle: String, denyTitle: String, over webView: WKWebView,
        completion: @escaping (Bool) -> Void)
    /// Asks whether the site at `host` may use the person's location. `remember` is true when the
    /// person asked for the answer to be kept; it is only offered when `offerRemember` is set.
    func presentLocationRequest(
        host: String, offerRemember: Bool, over webView: WKWebView,
        completion: @escaping (_ allowed: Bool, _ remember: Bool) -> Void)
}

public extension AlertPresenter {
    /// A presenter with no type filter of its own shows the plain panel.
    func presentOpenPanel(
        allowsMultipleSelection: Bool, allowsDirectories: Bool, allowedContentTypes: [UTType], over webView: WKWebView,
        completion: @escaping ([URL]?) -> Void
    ) {
        presentOpenPanel(
            allowsMultipleSelection: allowsMultipleSelection, allowsDirectories: allowsDirectories, over: webView,
            completion: completion)
    }

    /// A presenter with no location prompt of its own says no.
    func presentLocationRequest(
        host: String, offerRemember: Bool, over webView: WKWebView,
        completion: @escaping (_ allowed: Bool, _ remember: Bool) -> Void
    ) {
        completion(false, false)
    }

    func presentQuestion(
        _ question: String, detail: String, allowTitle: String, denyTitle: String, over webView: WKWebView,
        completion: @escaping (Bool) -> Void
    ) {
        presentConfirm(message: question, host: "", over: webView, onSuppress: nil, completion: completion)
    }
}
