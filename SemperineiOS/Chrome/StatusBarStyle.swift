// Licensed under GPL-3.0. See LICENSE.
//
//  StatusBarStyle.swift
//  SemperineiOS
//
//  The page runs under the status bar, so the time and battery must be dark over a light
//  page and light over a dark one, whatever the app's own appearance, as in Safari. The app
//  is forced dark while private, which left them white on white over a light page.
//
//  SwiftUI's root view controller sets the status bar from the app's appearance and asks no
//  child, so a transparent window of our own sits on top, takes no touches and owns the
//  status bar's style. Away from the page (typing, the Menu, the tab list) it follows the
//  app's appearance, as before.
//

import SwiftUI
import UIKit
import WebKit

/// How light the page is under the status bar.
enum PageTone: Equatable {
    case light, dark
}

/// Gives the status bar `style`, and `scheme` for when the style is `.default`.
struct StatusBarStyler: UIViewRepresentable {
    let style: UIStatusBarStyle
    let scheme: ColorScheme

    func makeUIView(context: Context) -> Anchor {
        let anchor = Anchor()
        anchor.isUserInteractionEnabled = false
        anchor.isAccessibilityElement = false
        return anchor
    }

    func updateUIView(_ anchor: Anchor, context: Context) {
        anchor.style = style
        anchor.scheme = scheme == .dark ? .dark : .light
        anchor.apply()
    }

    static func dismantleUIView(_ anchor: Anchor, coordinator: ()) {
        anchor.style = .default
        anchor.apply()
    }

    /// Finds the scene once it is in a window.
    final class Anchor: UIView {
        var style: UIStatusBarStyle = .default
        var scheme: UIUserInterfaceStyle = .unspecified

        override func didMoveToWindow() {
            super.didMoveToWindow()
            apply()
        }

        func apply() {
            guard let scene = window?.windowScene else { return }
            StatusBarOwner.shared.set(style, scheme: scheme, in: scene)
        }
    }
}

@MainActor
private final class StatusBarOwner {
    static let shared = StatusBarOwner()

    private var window: PassthroughWindow?
    private let controller = StyleController()

    func set(_ style: UIStatusBarStyle, scheme: UIUserInterfaceStyle, in scene: UIWindowScene) {
        if window?.windowScene !== scene {
            let window = PassthroughWindow(windowScene: scene)
            window.windowLevel = .normal + 1
            window.backgroundColor = .clear
            window.rootViewController = controller
            window.accessibilityElementsHidden = true
            // Shown, never made key: the app's own window keeps the keyboard and the focus.
            window.isHidden = false
            self.window = window
        }
        if window?.overrideUserInterfaceStyle != scheme {
            window?.overrideUserInterfaceStyle = scheme
            controller.setNeedsStatusBarAppearanceUpdate()
        }
        guard controller.style != style else { return }
        controller.style = style
        UIView.animate(withDuration: 0.25) { self.controller.setNeedsStatusBarAppearanceUpdate() }
    }
}

/// Every touch goes on to the app's own window beneath.
private final class PassthroughWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }
}

private final class StyleController: UIViewController {
    var style: UIStatusBarStyle = .default

    override var preferredStatusBarStyle: UIStatusBarStyle { style }
    override var preferredStatusBarUpdateAnimation: UIStatusBarAnimation { .fade }
    // The window on top answers for the home indicator too: it fades away, as the app asks.
    override var prefersHomeIndicatorAutoHidden: Bool { true }

    override func loadView() {
        let view = UIView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        self.view = view
    }
}

/// Reads how light the page is under the status bar: a snapshot of that strip, a few pixels
/// wide, taken when the page scrolls or loads, at most five times a second, and never while
/// it sits still.
@MainActor
final class PageToneReader {
    var onTone: ((PageTone) -> Void)?

    private weak var webView: WKWebView?
    private var observations: [NSKeyValueObservation] = []
    private var pending = false
    private var tone: PageTone?

    func watch(_ webView: WKWebView) {
        guard self.webView !== webView else { return }
        self.webView = webView
        tone = nil
        observations = [
            webView.scrollView.observe(\.contentOffset) { [weak self] _, _ in
                DispatchQueue.main.async { self?.schedule() }
            },
            webView.observe(\.isLoading) { [weak self] _, _ in
                DispatchQueue.main.async { self?.schedule() }
            },
        ]
        schedule()
    }

    private func schedule() {
        guard !pending else { return }
        pending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.pending = false
            self?.sample()
        }
    }

    private func sample() {
        guard let webView, let window = webView.window, onTone != nil else { return }
        let top = window.safeAreaInsets.top
        let width = webView.bounds.width
        guard top > 0, width > 0 else { return }
        let configuration = WKSnapshotConfiguration()
        configuration.rect = CGRect(x: 0, y: 0, width: width, height: top)
        configuration.snapshotWidth = 12
        configuration.afterScreenUpdates = false
        webView.takeSnapshot(with: configuration) { [weak self] image, _ in
            guard let self, let luminance = image?.averageLuminance else { return }
            // A band between the two keeps what it was, so a mid grey does not flicker.
            let next: PageTone? = luminance > 0.62 ? .light : luminance < 0.45 ? .dark : tone
            guard let next, next != tone else { return }
            tone = next
            onTone?(next)
        }
    }
}

private extension UIImage {
    /// The image's average relative luminance, 0 black to 1 white.
    var averageLuminance: CGFloat? {
        guard let cgImage else { return nil }
        let width = max(1, min(cgImage.width, 64)), height = max(1, min(cgImage.height, 64))
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        var total: CGFloat = 0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            total += 0.2126 * CGFloat(pixels[i]) + 0.7152 * CGFloat(pixels[i + 1]) + 0.0722 * CGFloat(pixels[i + 2])
        }
        return total / (255 * CGFloat(width * height))
    }
}
