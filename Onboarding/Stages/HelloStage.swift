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
            Text("Say Hi to Semperine")
                .font(NookDesign.Font.allo(22, weight: .semibold))
                .foregroundStyle(.white)
            Image("semperine-logo")
                .resizable()
                .scaledToFit()
                .frame(width: 128 ,height: 128)
            Text("A calm, fast browser for your Mac.")
                .font(NookDesign.Font.allo(14, weight: .semibold))
                .foregroundStyle(.white)
        }
    }
}
