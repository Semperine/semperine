// Licensed under GPL-3.0. See LICENSE.
//
//  HapticTaps.swift
//  NookiOS
//
//  A light tick under every tap on the app's own controls: the bar, the sheets,
//  Settings. One recognizer on the window does it, so no button has to remember.
//  Taps on the page are the page's business and stay silent.
//

import SwiftUI
import UIKit
import WebKit
import NookUI

struct HapticTaps: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView { Probe() }
    func updateUIView(_ view: UIView, context: Context) {}

    /// Invisible; it exists to learn which window the app is in.
    private final class Probe: UIView, UIGestureRecognizerDelegate {
        private weak var installedOn: UIWindow?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let window, installedOn !== window else { return }
            installedOn = window
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
            tap.cancelsTouchesInView = false
            tap.delaysTouchesEnded = false
            tap.delegate = self
            window.addGestureRecognizer(tap)
        }

        @objc private func tapped() { Haptics.tap() }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            var view = touch.view
            while let current = view {
                if current is WKWebView { return false }
                view = current.superview
            }
            Haptics.prepare()
            return true
        }

        func gestureRecognizer(
            _ recognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool { true }
    }
}
