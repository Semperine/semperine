// Licensed under GPL-3.0. See LICENSE.
//
//  PageSession+LinkPreview+iOS.swift
//  NookWeb
//
//  A long press on a link shows a preview of where it goes and a short menu. Left to
//  itself WebKit hands a tap on that preview to the system, which opens the link in
//  Safari. Here the menu is this browser's own and the preview opens in the page that
//  was pressed.
//

#if os(iOS)
import UIKit
import WebKit

extension PageSession {
    /// The name and argument order must match WKUIDelegate exactly: under any other
    /// spelling WebKit does not find it.
    @objc(webView:contextMenuConfigurationForElement:completionHandler:)
    public func webView(
        _ webView: WKWebView,
        contextMenuConfigurationForElement elementInfo: WKContextMenuElementInfo,
        completionHandler: @escaping (UIContextMenuConfiguration?) -> Void
    ) {
        guard let url = elementInfo.linkURL else {
            // Not a link, as with a picture: WebKit's own choices stand.
            completionHandler(UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { suggested in
                UIMenu(children: suggested)
            })
            return
        }
        completionHandler(UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self, weak webView] _ in
            UIMenu(children: [
                UIAction(title: "Open", image: UIImage(systemName: "arrow.up.right")) { _ in
                    self?.follow(url, in: webView)
                },
                UIAction(title: "Open in New Tab", image: UIImage(systemName: "plus.square.on.square")) { _ in
                    self?.openInNewTab(url, foreground: false)
                },
                UIAction(title: "Download Linked File", image: UIImage(systemName: "arrow.down.circle")) { _ in
                    guard let webView, ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return }
                    webView.startDownload(using: URLRequest(url: url)) { [weak self] download in
                        self?.controller?.sessionDelegate?.addDownload(
                            download, originalURL: url, suggestedFilename: url.lastPathComponent)
                    }
                },
                UIAction(title: "Copy Link", image: UIImage(systemName: "link")) { _ in
                    // A private tab's link stays on this device: no Universal Clipboard.
                    let local = self?.isPrivate ?? true
                    let link = self?.linkForSharing(url) ?? url
                    UIPasteboard.general.setItems([["public.url": link]], options: local ? [.localOnly: true] : [:])
                },
                UIAction(title: "Share", image: UIImage(systemName: "square.and.arrow.up")) { _ in
                    guard let webView, var host = webView.window?.rootViewController else { return }
                    while let top = host.presentedViewController { host = top }
                    let link = self?.linkForSharing(url) ?? url
                    let sheet = UIActivityViewController(activityItems: [link], applicationActivities: nil)
                    sheet.popoverPresentationController?.sourceView = webView
                    host.present(sheet, animated: true)
                },
            ])
        })
    }

    /// A tap on the preview follows the link here.
    @objc(webView:contextMenuForElement:willCommitWithAnimator:)
    public func webView(
        _ webView: WKWebView,
        contextMenuForElement elementInfo: WKContextMenuElementInfo,
        willCommitWithAnimator animator: any UIContextMenuInteractionCommitAnimating
    ) {
        guard let url = elementInfo.linkURL else { return }
        animator.preferredCommitStyle = .dismiss
        animator.addCompletion { [weak self, weak webView] in
            self?.follow(url, in: webView)
        }
    }

    /// Follows a link the person pressed. Web links load as links, never through the address
    /// field's search logic, which would send a mail or phone link to the search engine as
    /// words. Other apps' links go through the navigation policy, which asks first. Files and
    /// script, data and blob links are not followed from a preview.
    private func follow(_ url: URL, in webView: WKWebView?) {
        switch url.scheme?.lowercased() {
        case "http", "https": load(url)
        case "file", "javascript", "data", "blob", nil: return
        default: webView?.load(URLRequest(url: url))
        }
    }
}
#endif
