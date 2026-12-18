// Licensed under GPL-3.0. See LICENSE.
//
//  FolderTint.swift
//
//  The colours a bookmark folder can wear (owner, 2026-12-17: organize in bookmarks, "maybe
//  with different colors or folders that correspond… both desktop and mobile"). Stored as the
//  raw value in `Item.tint`, synced; a value from a newer build that this one does not know
//  shows as no colour.
//

import NookDesign
import NookTabsCore
import SwiftUI

public enum FolderTint: String, CaseIterable, Identifiable, Sendable {
    case red, orange, yellow, green, mint, blue, purple, pink, gray

    public var id: String { rawValue }

    public init?(_ item: Item) {
        guard let raw = item.tint, let tint = FolderTint(rawValue: raw) else { return nil }
        self = tint
    }

    public var name: String {
        switch self {
        case .gray: "Grey"
        default: rawValue.prefix(1).uppercased() + rawValue.dropFirst()
        }
    }

    public var color: Color {
        switch self {
        case .red: Color(red: 1.0, green: 0.27, blue: 0.23)
        case .orange: Color(red: 1.0, green: 0.58, blue: 0.0)
        case .yellow: Color(red: 1.0, green: 0.80, blue: 0.0)
        case .green: Color(red: 0.20, green: 0.78, blue: 0.35)
        case .mint: Color(red: 0.0, green: 0.78, blue: 0.75)
        case .blue: NookDesign.Surface.accent
        case .purple: Color(red: 0.69, green: 0.32, blue: 0.87)
        case .pink: Color(red: 1.0, green: 0.18, blue: 0.47)
        case .gray: Color(red: 0.56, green: 0.56, blue: 0.58)
        }
    }
}

/// A Colour submenu for a bookmark folder: None, then each colour with its swatch.
public struct FolderTintMenu: View {
    let current: FolderTint?
    let choose: (FolderTint?) -> Void

    public init(current: FolderTint?, choose: @escaping (FolderTint?) -> Void) {
        self.current = current
        self.choose = choose
    }

    public var body: some View {
        Menu {
            Button { choose(nil) } label: {
                if current == nil { Label("None", systemImage: "checkmark") } else { Text("None") }
            }
            Divider()
            ForEach(FolderTint.allCases) { tint in
                Button { choose(tint) } label: {
                    Label {
                        Text(tint.name)
                    } icon: {
                        Image(systemName: current == tint ? "checkmark.circle.fill" : "circle.fill")
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(tint.color)
                    }
                }
            }
        } label: {
            Label("Colour", systemImage: "paintpalette")
        }
    }
}
