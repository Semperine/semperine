// Licensed under GPL-3.0. See LICENSE.
//
//  StageIndicator.swift
//  Nook
//
//  Created by Maciek Bagiński on 17/02/2026.
//

import SwiftUI
import NookDesign

struct StageIndicator: View {

    var stages: Int
    var activeStage: Int

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            ForEach(0..<stages, id: \.self) { stage in
                // The step you are on stretches into a short pill.
                Capsule()
                    .fill(activeStage == stage ? NookDesign.Surface.ink : NookDesign.Surface.ink.opacity(0.25))
                    .frame(width: activeStage == stage ? 22 : 8, height: 8)
            }

        }
        .animation(NookDesign.Motion.spring, value: activeStage)
    }
}
