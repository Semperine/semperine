// Licensed under GPL-3.0. See LICENSE.
//
//  FInalStage.swift
//  Nook
//
//  Created by Maciek Bagiński on 19/02/2026.
//

import SwiftUI
import NookDesign

struct FinalStage: View {

    var body: some View {
        VStack(spacing: 24){
            Text("You're all set")
                .font(NookDesign.Font.display)
                .foregroundStyle(.primary)
            Text("Press Command-T for a new tab.")
                .font(NookDesign.Font.allo(15, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }
}
