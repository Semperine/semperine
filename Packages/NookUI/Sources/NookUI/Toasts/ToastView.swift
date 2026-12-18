// Licensed under GPL-3.0. See LICENSE.
//
//  ToastView.swift
//  Nook
//
//  Unified toast container component with standardized FindBar-style styling.
//

import SwiftUI
import NookDesign

/// A reusable toast container that provides standardized visual styling.
/// Use with `.transition(.toast)` and `.animation(NookDesign.Motion.standard, value: condition)` in parent.
struct ToastView<Content: View>: View {
    /// What VoiceOver says as the toast appears: a toast never takes focus, so it is spoken.
    let announcement: String?
    let content: Content

    init(announcement: String? = nil, @ViewBuilder content: () -> Content) {
        self.announcement = announcement
        self.content = content()
    }

    var body: some View {
        content
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .fixedSize(horizontal: true, vertical: false)
            .nookFloatingSurface(in: NookDesign.Radius.shape(NookDesign.Radius.xl))
            .onAppear { announceToast(announcement) }
            .onChange(of: announcement) { _, text in announceToast(text) }
    }
}

/// Speaks `text` through VoiceOver, if it is running; a toast that is not focused is not read.
func announceToast(_ text: String?) {
    guard let text, !text.isEmpty else { return }
    var announcement = AttributedString(text)
    announcement.accessibilitySpeechAnnouncementPriority = .high
    AccessibilityNotification.Announcement(announcement).post()
}

/// Custom toast transition matching FindBar animation exactly (opacity + blur)
extension AnyTransition {
    /// Toasts come and go at once (owner, 2026-12-14); they faded in from a blur.
    static var toast: AnyTransition { .identity }
}


// MARK: - Toast Content Helpers

/// Standard icon + text toast content with the default icon styling
struct ToastContent: View {
    let icon: String
    let text: String
    var iconForeground: Color = .secondary
    var textForeground: Color = .primary

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(iconForeground)
                .frame(width: 20, height: 20)

            Text(text)
                .font(NookDesign.Font.allo(14, weight: .medium))
                .foregroundStyle(textForeground)
        }
    }
}

/// Multi-line toast content for showing a title with a subtitle
struct ToastContentWithSubtitle: View {
    let icon: String
    let title: String
    let subtitle: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 20, height: 20)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(NookDesign.Font.allo(14, weight: .medium))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(NookDesign.Font.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
