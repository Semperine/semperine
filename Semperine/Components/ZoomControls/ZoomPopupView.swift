// Licensed under GPL-3.0. See LICENSE.
//
//  ZoomPopupView.swift
//  Nook
//
//  Created by Jonathan Caudill on 13/10/2025.
//

import SwiftUI
import NookDesign

struct ZoomPopupView: View {
    @Environment(\.nookPrivateSurfaces) private var isPrivate
    var zoomManager: ZoomManager
    let onZoomIn: () -> Void
    let onZoomOut: () -> Void
    let onZoomReset: () -> Void
    let onDismiss: () -> Void

    @State private var isVisible = false
    @State private var hideTimer: Timer?

    var body: some View {
        // Just the three controls: - button, percentage, + button
        HStack(spacing: 8) {
            // Zoom out button
            Button(action: {
                onZoomOut()
                resetHideTimer()
            }) {
                Image(systemName: "minus")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 30, height: 30)
                    .background(NookDesign.Surface.fillPressed(private: isPrivate), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(PlainButtonStyle())
            .accessibilityLabel("Zoom Out")
            .help("Zoom Out")
            .disabled(zoomManager.isAtMinimumZoom)

            // Current zoom percentage (clickable for reset)
            Button(action: {
                onZoomReset()
                resetHideTimer()
            }) {
                Text(zoomManager.getZoomPercentageDisplay())
                    .font(NookDesign.Tab.font.monospacedDigit())
                    .foregroundStyle(.primary)
                    .frame(minWidth: 52, minHeight: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PlainButtonStyle())

            // Zoom in button
            Button(action: {
                onZoomIn()
                resetHideTimer()
            }) {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 30, height: 30)
                    .background(NookDesign.Surface.fillPressed(private: isPrivate), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(PlainButtonStyle())
            .accessibilityLabel("Zoom In")
            .help("Zoom In")
            .disabled(zoomManager.isAtMaximumZoom)
        }
        // A pill with round buttons, as the find bar and This Page's zoom row.
        .padding(8)
        .nookFloatingSurface(in: NookDesign.Radius.shape(23))
        .opacity(isVisible ? 1.0 : 0.0)
        .onAppear {
            isVisible = true
            startHideTimer()
        }
        .onChange(of: zoomManager.currentZoomLevel) {
            resetHideTimer()
        }
        .onDisappear {
            hideTimer?.invalidate()
        }
    }

    // MARK: - Timer Management

    private func startHideTimer() {
        hideTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: false) { _ in
            onDismiss()
        }
    }

    private func resetHideTimer() {
        hideTimer?.invalidate()
        startHideTimer()
    }
}

// MARK: - Preview

#Preview {
    ZoomPopupView(
        zoomManager: ZoomManager(),
        onZoomIn: {},
        onZoomOut: {},
        onZoomReset: {},
        onDismiss: {}
    )
    .padding()
    .background(Color.gray.opacity(0.3))
}

