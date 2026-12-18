// Licensed under GPL-3.0. See LICENSE.
//
//  CopyURLToast.swift
//  Nook
//
//  Created on 2025-01-XX.
//

import SwiftUI
import NookDesign
import NookWeb

public struct CopyURLToast: View {
    @Environment(BrowserWindowState.self) private var windowState: BrowserWindowState?

    private let title: String

    public init(title: String? = nil) {
        self.title = title ?? "Copied Current URL"
    }

    public var body: some View {
        ToastView(announcement: title) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 20)

                Text(title)
                    .font(NookDesign.Font.allo(14, weight: .medium))
                    .foregroundStyle(.primary)
            }
        }
        .transition(.toast)
        .onAppear {
            // Auto-dismiss after 2 seconds
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                windowState?.isShowingCopyURLToast = false
            }
        }
        .onTapGesture {
            windowState?.isShowingCopyURLToast = false
        }
    }
}

