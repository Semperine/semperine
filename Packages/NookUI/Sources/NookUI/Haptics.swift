// Licensed under GPL-3.0. See LICENSE.
//
//  Haptics.swift
//  NookUI
//
//  The one platform split in NookUI's own code: AppKit's alignment feedback has no
//  cross-platform spelling.
//

#if os(macOS)
import AppKit
#else
import UIKit
#endif

public enum Haptics {
    /// The small click the sidebar plays when a selection snaps into place.
    @MainActor public static func alignment() {
        #if os(macOS)
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        #else
        UISelectionFeedbackGenerator().selectionChanged()
        #endif
    }

    #if os(iOS)
    /// One generator for every tick, kept warm, so a tick lands on the touch and not a beat after.
    @MainActor private static let light = UIImpactFeedbackGenerator(style: .light)
    #endif

    /// A light tick under a tap. The phone plays it for every control; the Mac has no counterpart.
    @MainActor public static func tap() {
        #if os(iOS)
        light.impactOccurred()
        light.prepare()
        #endif
    }

    /// Wakes the Taptic Engine as a finger comes down, so the tick when it lifts is immediate.
    @MainActor public static func prepare() {
        #if os(iOS)
        light.prepare()
        #endif
    }
}
