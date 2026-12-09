// Licensed under GPL-3.0. See LICENSE.
//
//  RadialMenu.swift
//  NookiOS
//
//  The soap bubble the app draws where something is blown up and bursts (the reload, a
//  tab being closed), and the ground behind the tab view in a bubble's colours.
//

import SwiftUI
import NookDesign
import NookUI

/// The two things only the bar's address field can do, asked of it from elsewhere.
enum RadialItem: String {
    case newTab, search
}

/// A soap bubble made of the system's own glass: the page behind bends through it and
/// little else is drawn. A thin film of colour clings to the rim and turns slowly about the
/// upright axis, as a bubble does hanging in the air, so the colours cross it from one
/// side to the other. The lights on it stay where they are: the room does not turn.
struct Bubble: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let film: [Color] = [
        Color(hex: "#FF5FB0"), Color(hex: "#FFB347"), Color(hex: "#3EE6A8"),
        Color(hex: "#3FA9FF"), Color(hex: "#A070FF"), Color(hex: "#FF5FB0"),
    ]
    /// One full turn.
    private static let period: Double = 28

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { time in
                let t = time.date.timeIntervalSinceReferenceDate
                let turn = reduceMotion ? 0.3 : (t / Self.period).truncatingRemainder(dividingBy: 1)
                let wobble = reduceMotion ? 0 : sin(t * 1.1) * 0.018
                ZStack {
                    Color.clear.glassEffect(.clear.interactive(), in: Circle())
                    // The film, wrapped round the bubble: a band of colour twice the width
                    // sliding across, seen only where the film is thick, toward the rim.
                    LinearGradient(colors: Self.film + Self.film.dropFirst(), startPoint: .leading, endPoint: .trailing)
                        .frame(width: side * 4)
                        .offset(x: side * (1 - 2 * turn))
                        .frame(width: side, height: side)
                        .mask {
                            RadialGradient(
                                colors: [.clear, .clear, .white.opacity(0.25), .white],
                                center: .center, startRadius: 0, endRadius: side / 2)
                        }
                        .clipShape(Circle())
                        .opacity(0.34)
                        .blur(radius: 1.5)
                    // The rim: the film edge on, a hair of colour and a hair of light.
                    LinearGradient(colors: Self.film + Self.film.dropFirst(), startPoint: .leading, endPoint: .trailing)
                        .frame(width: side * 4)
                        .offset(x: side * (2 * turn - 1))
                        .frame(width: side, height: side)
                        .mask { Circle().strokeBorder(lineWidth: 1) }
                        .opacity(0.7)
                    Circle().strokeBorder(.white.opacity(0.4), lineWidth: 0.5)
                    // The window: the bright light, high on the leading side.
                    Ellipse()
                        .fill(.white.opacity(0.85))
                        .frame(width: side * 0.3, height: side * 0.15)
                        .blur(radius: side * 0.035)
                        .rotationEffect(.degrees(-38))
                        .offset(x: -side * 0.2, y: -side * 0.25)
                    // Its echo, low on the other side, bent along the rim.
                    Circle()
                        .trim(from: 0.07, to: 0.19)
                        .stroke(.white.opacity(0.5), style: StrokeStyle(lineWidth: side * 0.045, lineCap: .round))
                        .blur(radius: side * 0.03)
                        .padding(side * 0.13)
                }
                .scaleEffect(x: 1 + wobble, y: 1 - wobble)
            }
        }
        .shadow(color: .black.opacity(0.16), radius: 10, y: 5)
    }
}

/// The bubble menu's ground: one soft gradient in a bubble's colours, as if the screen
/// were the inside of one. In the dark it is a slate with the colours deep in it, light enough that a dark page's card stands off it; in
/// the light it is the pale film itself. Grain keeps it from looking printed.
struct BubbleBackdrop: View {
    @Environment(\.colorScheme) private var scheme

    private static let grain: UIImage = {
        let side = 96
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
            var seed: UInt64 = 0x9E3779B97F4A7C15
            for y in 0..<side {
                for x in 0..<side {
                    seed = seed &* 6364136223846793005 &+ 1442695040888963407
                    let v = CGFloat((seed >> 33) & 0xFF) / 255
                    UIColor(white: v, alpha: 1).setFill()
                    context.fill(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        }
    }()

    private static let dark: [Color] = [
        Color(hex: "#1B2230"), Color(hex: "#20212C"), Color(hex: "#2B2238"),
        Color(hex: "#22313A"), Color(hex: "#302E3E"), Color(hex: "#3A2C40"),
        Color(hex: "#33282A"), Color(hex: "#292638"), Color(hex: "#1E2B3C"),
    ]
    private static let light: [Color] = [
        Color(hex: "#DCEBFF"), Color(hex: "#F4EEFF"), Color(hex: "#FFE3F1"),
        Color(hex: "#DDF7EC"), Color(hex: "#FBFAFF"), Color(hex: "#FFEAD9"),
        Color(hex: "#FFE9D2"), Color(hex: "#EDE4FF"), Color(hex: "#D9F0FF"),
    ]

    var body: some View {
        MeshGradient(
            width: 3, height: 3,
            points: [
                [0, 0], [0.5, 0], [1, 0],
                [0, 0.45], [0.55, 0.5], [1, 0.55],
                [0, 1], [0.5, 1], [1, 1],
            ],
            colors: scheme == .dark ? Self.dark : Self.light
        )
        .overlay {
            Image(uiImage: Self.grain)
                .resizable(resizingMode: .tile)
                .opacity(scheme == .dark ? 0.06 : 0.04)
                .blendMode(.overlay)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}
