// Licensed under GPL-3.0. See LICENSE.
//
//  View+Surface.swift
//  Nook
//
//  The surface recipes every layer goes through. Nook draws no Liquid Glass: floating layers
//  are solid cards, sidebar chrome and rows are Surface fills.
//

import SwiftUI

private struct DefaultSpaceThemeKey: EnvironmentKey {
    static let defaultValue = false
}

private struct PrivateSurfacesKey: EnvironmentKey {
    static let defaultValue = false
}

public extension EnvironmentValues {
    /// True in private browsing (a Mac private window, the phone's private tabs): grounds,
    /// cards and plates take the private colours.
    var nookPrivateSurfaces: Bool {
        get { self[PrivateSurfacesKey.self] }
        set { self[PrivateSurfacesKey.self] = newValue }
    }

    /// True while the chrome shows a space with no custom theme.
    var nookUsesDefaultSpaceTheme: Bool {
        get { self[DefaultSpaceThemeKey.self] }
        set { self[DefaultSpaceThemeKey.self] = newValue }
    }
}

public extension View {
    /// A soft page-frame shadow, drawn separately from live WebKit content.
    /// Removing the silhouette's fill keeps split gutters transparent to the window theme.
    func nookWebPageShadow<S: Shape>(in shape: S, enabled: Bool = true) -> some View {
        background {
            if enabled {
                shape.fill(Color.black)
                    .shadow(color: .black.opacity(0.20), radius: 6, x: 0, y: 2)
                    .shadow(color: .black.opacity(0.08), radius: 1, x: 0, y: 0)
                    // A soft, wide lift, so the page frame stands off the sidebar in dark mode,
                    // where the two tight ones vanish into the ground (owner, 2026-12-13: "a
                    // light shadow to add more depth and separation").
                    .shadow(color: .black.opacity(0.22), radius: 18, x: 0, y: 6)
                    .overlay {
                        shape.fill(Color.black).blendMode(.destinationOut)
                    }
                    // Only the shadow is composited; the page and its video layers
                    // remain outside this group.
                    .compositingGroup()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }

    /// A layer that floats over content: solid raised card, hairline edge, floating shadow.
    func nookFloatingSurface<S: InsettableShape>(in shape: S) -> some View {
        modifier(FloatingSurface(shape: shape))
    }

    /// Controls over video: a dark scrim, whatever the page or appearance.
    func nookMediaControl<S: Shape>(in shape: S) -> some View {
        background(shape.fill(NookDesign.Surface.mediaScrim))
    }

    /// Anything chosen from a set outside the tab list (Settings sidebar, library tabs, history):
    /// a solid raised fill and hairline, readable on plain backgrounds. Tab rows use
    /// `nookTabSurface`. Branch-free; the row applies its own `.raised` elevation.
    func nookRowSelection(_ isSelected: Bool, radius: CGFloat = NookDesign.Radius.md) -> some View {
        let shape = NookDesign.Radius.shape(radius)
        return background(shape.fill(isSelected ? NookDesign.Surface.raised : .clear))
            .overlay(shape.strokeBorder(NookDesign.Surface.hairline.opacity(isSelected ? 1 : 0), lineWidth: NookDesign.Size.hairlineWidth))
    }

    /// A sidebar chrome control or group: history, sidebar and AI toggles, bottom bar buttons,
    /// search fields, filter chips. `tint` marks the chosen one of a set.
    func nookControlSurface<S: InsettableShape>(_ isOn: Bool = true, tint: Color? = nil, in shape: S) -> some View {
        background(shape.fill(isOn ? (tint?.opacity(NookDesign.Surface.tintOpacity) ?? NookDesign.Surface.fill) : .clear))
    }
}

/// Native tab interaction; Reduce Motion keeps the pressed card at its original scale.
public struct NookTabButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let onPress: (() -> Void)?

    /// `onPress` runs as the button goes down, ahead of the action on release.
    public init(onPress: (() -> Void)? = nil) { self.onPress = onPress }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, pressed in if pressed { onPress?() } }
    }
}

/// A plain button that reports the press, so a favorite selects before the click ends.
public struct NookPressButtonStyle: ButtonStyle {
    private let onPress: () -> Void

    public init(onPress: @escaping () -> Void) { self.onPress = onPress }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, pressed in if pressed { onPress() } }
    }
}

public extension View {
    /// Tab card shared by sidebar rows, split rows and native drag previews: the theme-tinted
    /// selection fill, a hover fill, and a continuous `Tab.radius` shape.
    func nookTabSurface(selected: Bool, hovered: Bool = false) -> some View {
        modifier(TabSurface(selected: selected, hovered: hovered))
    }
}

/// `nookTabSurface`: the row's plate, the private step in private browsing.
private struct TabSurface: ViewModifier {
    let selected: Bool
    let hovered: Bool
    @Environment(\.nookPrivateSurfaces) private var isPrivate

    func body(content: Content) -> some View {
        let shape = NookDesign.Radius.shape(NookDesign.Tab.radius)
        content.clipShape(shape)
            .background(shape.fill(selected ? NookDesign.Surface.selection(private: isPrivate)
                                   : hovered ? NookDesign.Surface.fill(private: isPrivate) : .clear))
            .contentShape(shape)
    }
}

/// `nookFloatingSurface`: the raised card, near black in a private window.
private struct FloatingSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.nookPrivateSurfaces) private var isPrivate

    func body(content: Content) -> some View {
        content.clipShape(shape)
            .background(shape.fill(NookDesign.Surface.raised(private: isPrivate)))
            .overlay(shape.strokeBorder(NookDesign.Surface.hairline, lineWidth: NookDesign.Size.hairlineWidth))
            .nookElevation(.floating)
    }
}
