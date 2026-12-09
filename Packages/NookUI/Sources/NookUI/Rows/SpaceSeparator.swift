// Licensed under GPL-3.0. See LICENSE.
//
//  SpaceSeparator.swift
//  Nook
//
//  Created by Maciek Bagiński on 30/07/2025.
//
import SwiftUI
import NookDesign

/// The rule between pinned and loose tabs, with Clear on hover. Semperine has no AI, so the
/// old Organize button and its working wave are gone.
public struct SpaceSeparator: View {
    @Binding var isHovering: Bool
    let onClear: () -> Void
    let tabCount: Int
    let clearCount: Int
    @State private var isClearHovered: Bool = false

    public init(
        isHovering: Binding<Bool>,
        onClear: @escaping () -> Void,
        tabCount: Int,
        clearCount: Int
    ) {
        self._isHovering = isHovering
        self.onClear = onClear
        self.tabCount = tabCount
        self.clearCount = clearCount
    }

    public var body: some View {
        HStack(spacing: 0) {
            Rectangle()
                .fill(NookDesign.Surface.hairline)
                .frame(height: NookDesign.Size.hairlineWidth)
                .padding(.horizontal, NookDesign.Spacing.md)
                .animation(NookDesign.Motion.quick, value: isHovering)

            // Clear button (trailing side)
            if clearCount > 0 && isHovering {
                Button(action: onClear) {
                    HStack(spacing: NookDesign.Spacing.xs) {
                        Image(systemName: "arrow.down")
                            .font(NookDesign.Font.caption)
                        Text("Clear")
                            .font(NookDesign.Font.caption)
                    }
                    .foregroundStyle(isClearHovered ? .primary : .tertiary)
                    .padding(.horizontal, NookDesign.Spacing.xs)
                }
                .buttonStyle(PlainButtonStyle())
                .help("Close every tab but the current one")
                .transition(.blur.animation(NookDesign.Motion.quick))
                .onHoverTracking { state in
                    isClearHovered = state
                }
            }
        }
        .frame(height: NookDesign.Size.rowGlyph + NookDesign.Spacing.xxs)
        .frame(maxWidth: .infinity)
    }

}
