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

    /// The ink, near black or near white with a trace of the accent's blue: the chrome's one
    /// emphasis colour.
    private static let monochrome = NookDesign.Surface.ink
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
