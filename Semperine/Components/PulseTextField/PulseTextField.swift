// Licensed under GPL-3.0. See LICENSE.
//
//  NookTextField.swift
//  Nook
//
//  Created by Maciek Bagiński on 05/08/2025.
//

import SwiftUI
import NookDesign

struct NookTextField: View {
    // MARK: - Types
    enum Variant {
        case `default`
        case error
    }
    
    // MARK: - Properties
    let placeholder: String
    let variant: Variant
    let hasError: Bool
    let iconName: String?
    /// What VoiceOver calls the field; the placeholder when there is none.
    let label: String?
    /// What the field holds, for AutoFill: a user name, say.
    let contentType: NSTextContentType?
    /// Takes the keyboard when it appears, as a dialog's first field should.
    let focusesOnAppear: Bool
    
    @Binding var text: String
    @FocusState private var isFocused: Bool
    
    // MARK: - Initializers
    init(
        text: Binding<String>,
        placeholder: String,
        variant: Variant = .default,
        hasError: Bool = false,
        iconName: String? = nil,
        label: String? = nil,
        contentType: NSTextContentType? = nil,
        focusesOnAppear: Bool = false
    ) {
        self._text = text
        self.placeholder = placeholder
        self.variant = variant
        self.hasError = hasError
        self.iconName = iconName
        self.label = label
        self.contentType = contentType
        self.focusesOnAppear = focusesOnAppear
    }
    
    // MARK: - Body
    var body: some View {
        HStack(spacing: 12) {
            if let iconName = iconName {
                Image(systemName: iconName)
                    .font(NookDesign.Font.body)
                    .foregroundStyle(iconColor)
                    .frame(width: 16, height: 16)
                    .accessibilityHidden(true)
            }
            
            TextField(placeholder, text: $text)
                .font(NookDesign.Font.bodyRegular)
                .foregroundStyle(textColor)
                .textFieldStyle(PlainTextFieldStyle())
                .textContentType(contentType)
                .focused($isFocused)
                .accessibilityLabel(label ?? placeholder)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 16)
        .background(backgroundColor)
        .overlay(
            NookDesign.Radius.shape(NookDesign.Radius.lg)
                .stroke(borderColor, lineWidth: borderWidth)
        )
        .clipShape(NookDesign.Radius.shape(NookDesign.Radius.lg))
        .animation(NookDesign.Motion.quick, value: isFocused)
        .animation(NookDesign.Motion.quick, value: hasError)
        .accessibilityValue(hasError ? "Error" : "")
        .onAppear {
            guard focusesOnAppear else { return }
            // After the dialog has cleared the page's focus (DialogView), not before it.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { isFocused = true }
        }
    }
    
    // MARK: - Computed Properties
    private var backgroundColor: Color {
        if hasError {
            return Color.red.opacity(0.05)
        }
        
        switch variant {
        case .default:
            return isFocused ? Color.primary.opacity(0.08) : Color.primary.opacity(0.05)
        case .error:
            return Color.red.opacity(0.05)
        }
    }
    
    private var textColor: Color {
        if hasError {
            return Color.red
        }
        
        switch variant {
        case .default, .error:
            return Color.primary
        }
    }
    
    private var iconColor: Color {
        if hasError {
            return Color.red
        }
        
        switch variant {
        case .default, .error:
            return Color.primary.opacity(0.6)
        }
    }
    
    private var borderColor: Color {
        if hasError {
            return Color.red
        }
        
        switch variant {
        case .default:
            return isFocused ? Color.primary.opacity(0.2) : Color.primary.opacity(0.1)
        case .error:
            return Color.red
        }
    }
    
    private var borderWidth: CGFloat {
        if isFocused || hasError {
            return 1.5
        }
        return 1
    }
}
