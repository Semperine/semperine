// Licensed under GPL-3.0. See LICENSE.
//
//  StageFooter.swift
//  Nook
//
//  Created by Maciek Bagiński on 17/02/2026.
//

import NookDesign
import SwiftUI

struct StageFooter: View {
    var currentStage: Int
    var totalStages: Int = 3
    var isLoading: Bool = false
    var onContinue: () -> Void
    var onBack: () -> Void
    var onSkip: (() -> Void)? = nil

    var secondaryText: String {
        switch currentStage {
        case 0: return ""
        case 1: return "Skip"
        default: return "Back"
        }
    }

    var primaryText: String {
        if isLoading {
            return "Importing data..."
        } else if currentStage == totalStages - 1 {
            return "Start browsing"
        } else {
            switch currentStage {
            case 0: return "Get Started"
            case 1: return "Move your data"
            default: return "Continue"
            }
        }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Button {
                onContinue()
            } label: {
                HStack {
                    Text(primaryText)
                        .font(NookDesign.Font.allo(15, weight: .semibold))
                        .foregroundStyle(.white)
                        .contentTransition(.numericText(value: Double(primaryText.count)))
                    if(isLoading) {
                        RoundedSpinner()
                            .frame(width: 14, height: 14)
                    } else {
                        Image(systemName: "return")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                        
                    }

                }
                .padding(.vertical, 12)
                .padding(.horizontal, 24)
                .background(NookDesign.Surface.accent, in: Capsule())
            }
            .buttonStyle(ScaleButtonStyle())
            .disabled(isLoading)
            if !(currentStage == 0) {
                Button {
                    if currentStage == 1, let onSkip { onSkip() } else { onBack() }
                } label: {
                    Text(secondaryText)
                        .font(NookDesign.Font.allo(15, weight: .semibold))
                        .foregroundStyle(.primary)
                        .padding(.vertical, 12)
                        .padding(.horizontal, 20)
                        .background(NookDesign.Surface.fillPressed, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isLoading)
                // With the keyboard on Back or Skip, Return does that, never the root's Continue.
                .onKeyPress(.return) {
                    guard !isLoading else { return .ignored }
                    if currentStage == 1, let onSkip { onSkip() } else { onBack() }
                    return .handled
                }
            }

        }
    }
}
