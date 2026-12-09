// Licensed under GPL-3.0. See LICENSE.
//
//  GradientColorManager.swift
//  Nook
//
//  Publishes the active space's accent color. The type name predates the
//  Phase 2 remodel; it no longer holds a gradient, only the one color
//  derived from it.
//

import AppKit
import SwiftUI
import NookDesign

@MainActor
final class GradientColorManager: ObservableObject {
    @Published private(set) var accentColor: Color = SpaceGradient.neutral.primaryColor
    @Published private(set) var accentNSColor: NSColor = NSColor(SpaceGradient.neutral.primaryColor)

    /// What marks a choice or progress: monochrome while the chrome is neutral, the chosen
    /// theme's accent once there is one.
    var highlightColor: Color { isNeutral ? Self.monochrome : accentColor }

    /// Near-black on light, near-white on dark: the chrome's one emphasis color.
    private static let monochrome = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(white: 0.92, alpha: 1) : NSColor(white: 0.13, alpha: 1)
    })
    @Published private(set) var isNeutral = true

    /// Set the accent with no animation (window setup, non-active windows).
    func setImmediate(_ gradient: SpaceGradient) {
        isNeutral = gradient == .neutral
        var tx = Transaction()
        tx.disablesAnimations = true
        withTransaction(tx) {
            accentColor = gradient.primaryColor
            accentNSColor = NSColor(gradient.primaryColor)
        }
    }
}
