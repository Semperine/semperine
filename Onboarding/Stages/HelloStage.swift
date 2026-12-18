// Licensed under GPL-3.0. See LICENSE.
//
//  HelloStage.swift
//  Nook
//
//  Created by Maciek Bagiński on 19/02/2026.
//

import SwiftUI
import NookDesign

struct HelloStage: View {

    var body: some View {
        VStack(spacing: 24){
            Text("This is Semperine")
                .font(NookDesign.Font.display)
                .foregroundStyle(.primary)
            Image("semperine-logo")
                .resizable()
                .scaledToFit()
                .frame(width: 128 ,height: 128)
            Text("A web browser with no AI in it. It blocks ads and trackers, and what you do stays yours.")
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
                .font(NookDesign.Font.allo(15, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }
}
