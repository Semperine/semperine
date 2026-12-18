// Licensed under GPL-3.0. See LICENSE.
//
//  ChromeKit.swift
//  NookiOS
//
//  The small pieces every phone surface shares, so they all move the same way:
//  a press that springs, a fold that opens and closes at its real height, and
//  the short notice that drops from the top.
//

import SwiftUI
import NookDesign
import NookWeb

/// Dims a control under the finger, at once, with no shrink or spring back (owner,
/// 2026-12-14: the press bounce goes too). `scale` is kept so callers need no change.
struct BouncyPress: ButtonStyle {
    var scale: CGFloat = 0.92

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// Content that opens and closes at its measured height, clipped.
struct Fold<Content: View>: View {
    let isOpen: Bool
    @ViewBuilder let content: Content

    @State private var height: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) { content }
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .frame(height: isOpen ? (height > 0 ? height : nil) : 0, alignment: .top)
            .clipped()
            .opacity(isOpen ? 1 : 0)
            .allowsHitTesting(isOpen)
            .accessibilityHidden(!isOpen)
            // At once, as folders (owner, 2026-12-14).
            .transaction(value: isOpen) { $0.animation = nil; $0.disablesAnimations = true }
    }
}

/// One row of a sheet's card: glyph, title, something trailing.
struct SheetRow<Trailing: View>: View {
    let symbol: String
    let title: String
    var tint: Color = .primary
    @ViewBuilder var trailing: Trailing

    /// A tall row, a full grey glyph and a heavy title: read at a glance, hit without aiming.
    static var height: CGFloat { 64 }
    static var inset: CGFloat { 20 }

    var body: some View {
        HStack(spacing: NookDesign.Spacing.lg) {
            Glyph(symbol, size: 21)
                .foregroundStyle(tint == .primary ? AnyShapeStyle(.secondary) : AnyShapeStyle(tint))
                .frame(width: 28)
            Text(title)
                .font(NookDesign.Font.title)
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .layoutPriority(1)
            Spacer(minLength: NookDesign.Spacing.md)
            trailing
        }
        .padding(.horizontal, SheetRow.inset)
        .frame(height: SheetRow.height)
        .contentShape(Rectangle())
    }
}

extension SheetRow where Trailing == EmptyView {
    init(symbol: String, title: String, tint: Color = .primary) {
        self.init(symbol: symbol, title: title, tint: tint) { EmptyView() }
    }
}

/// A rounded card of rows on a sheet.
struct SheetCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .background(NookDesign.Surface.raised, in: NookDesign.Radius.shape(SheetCardMetrics.radius))
            .clipShape(NookDesign.Radius.shape(SheetCardMetrics.radius))
    }
}

enum SheetCardMetrics {
    static let radius: CGFloat = 30
}

/// The hairline between two rows of a card, short of both edges.
struct SheetRule: View {
    var body: some View {
        NookDesign.Surface.hairline
            .frame(height: NookDesign.Size.hairlineWidth)
            .padding(.horizontal, 20)
    }
}

/// The quiet name over a card of rows.
struct SheetHeader: View {
    let title: String

    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(NookDesign.Font.bodyRegular.weight(.medium))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, NookDesign.Spacing.lg)
            .padding(.top, NookDesign.Spacing.md)
            .padding(.bottom, -NookDesign.Spacing.sm)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A few words that drop in under the status bar and leave on their own.
struct NoticeBanner: View {
    let text: String

    var body: some View {
        Text(text)
            .font(NookDesign.Font.bodyRegular.weight(.semibold))
            .foregroundStyle(.primary)
            .padding(.horizontal, NookDesign.Spacing.xxl)
            .frame(minHeight: 52)
            .background(NookDesign.Surface.raised, in: Capsule())
            .overlay { Capsule().strokeBorder(NookDesign.Surface.hairline, lineWidth: NookDesign.Size.hairlineWidth) }
            .shadow(color: .black.opacity(0.25), radius: 10, y: 3)
            .accessibilityAddTraits(.isStaticText)
    }
}

/// One glyph, by the name the code has always used for it. The names that have a drawing in
/// the app's own set (Phosphor, duotone, MIT) use it, a size up so it reads round and full;
/// anything else falls back to the system symbol of that name.
struct Glyph: View {
    let symbol: String
    let size: CGFloat

    init(_ symbol: String, size: CGFloat) {
        self.symbol = symbol
        self.size = size
    }

    private static let drawn: [String: String] = [
        "gearshape.fill": "gear", "gearshape": "gear",
        "magnifyingglass": "magnifying-glass", "plus.magnifyingglass": "magnifying-glass-plus",
        "doc.plaintext": "article", "eye.slash.fill": "ghost", "trash": "trash",
        "shield.lefthalf.filled": "shield-check", "rectangle.badge.xmark": "cookie",
        "icloud.fill": "cloud", "icloud.slash": "cloud-slash",
        "circle.lefthalf.filled": "circle-half", "power": "power", "archivebox.fill": "archive",
        "clock.arrow.circlepath": "clock-counter-clockwise", "clock": "clock",
        "square.and.arrow.up": "export", "link": "link", "translate": "translate",
        "desktopcomputer": "desktop", "laptopcomputer": "laptop", "iphone": "device-mobile",
        "ipad": "device-mobile", "laptopcomputer.and.iphone": "devices",
        "arrow.triangle.2.circlepath": "arrows-clockwise", "arrow.clockwise": "arrow-clockwise",
        "memorychip": "cpu", "lock.fill": "lock", "square.on.square": "cards", "globe": "globe",
        "mic.fill": "microphone", "ellipsis": "dots-three", "plus": "plus", "minus": "minus",
        "xmark": "x", "xmark.circle.fill": "x-circle", "slider.horizontal.3": "sliders",
        "chevron.left": "caret-left", "chevron.right": "caret-right",
        "chevron.down": "caret-down", "chevron.up": "caret-up",
        "bookmark": "bookmark-simple", "bookmark.fill": "bookmark-simple-fill", "folder": "folder", "folder.fill": "folder-fill",
    ]

    var body: some View {
        if let name = Self.drawn[symbol] {
            // Decorative: the control around it carries the words. As a named image VoiceOver
            // read the file's name ("dots-three").
            Image(decorative: "Icons/\(name)")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: size * 1.4, height: size * 1.4)
        } else {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
        }
    }
}

/// A site's own icon beside a suggestion, when the phone already has it. Nothing is fetched
/// for this: a site never visited shows the glyph instead.
struct SiteIcon: View {
    let url: URL
    let fallback: String

    @State private var image: Image?

    var body: some View {
        Group {
            if let image {
                image
                    .resizable()
                    .scaledToFit()
                    .frame(width: NookDesign.Size.favicon, height: NookDesign.Size.favicon)
                    .clipShape(NookDesign.Radius.shape(NookDesign.Radius.xs))
            } else {
                Glyph(fallback, size: NookDesign.Size.rowGlyph)
                    .foregroundStyle(.secondary)
            }
        }
        .task(id: url) {
            guard let host = FaviconCache.key(for: url),
                  let cached = await FaviconCache.shared.cachedImage(for: host) else { return image = nil }
            image = Image(platformImage: cached)
        }
    }
}

/// What the bar, the panel and the Menu are made of: one flat colour and a hairline. Private
/// browsing is told apart by going pure black, not by an edge.
struct ChromeFill<S: InsettableShape>: View {
    let shape: S
    let color: Color

    var body: some View {
        ZStack {
            shape.fill(color)
            shape.strokeBorder(NookDesign.Surface.hairline, lineWidth: NookDesign.Size.hairlineWidth)
        }
    }
}
