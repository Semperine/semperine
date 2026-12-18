// Licensed under GPL-3.0. See LICENSE.
//
//  DialogManager.swift
//  Nook
//
//  Created by Maciek Bagiński on 04/08/2025.
//

import Observation
import SwiftUI
import Garnish
import NookDesign

@MainActor
@Observable
class DialogManager {
    var isVisible: Bool = false
    var activeDialog: AnyView?

    private var tabKeyMonitor: Any?

    // MARK: - Presentation

    func showDialog<Content: View>(_ dialog: Content) {
        activeDialog = AnyView(dialog)
        isVisible = true
        installTabKeyMonitor()
    }

    func showDialog<Content: View>(@ViewBuilder builder: () -> Content) {
        showDialog(builder())
    }

    func closeDialog() {
        guard isVisible else {
            activeDialog = nil
            return
        }

        isVisible = false
        removeTabKeyMonitor()
        // A dialog shown during the fade (a second extension prompt) must not be cleared with it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard self?.isVisible == false else { return }
            self?.activeDialog = nil
        }
    }

    // MARK: - Tab Key Keeping

    private func installTabKeyMonitor() {
        guard tabKeyMonitor == nil else { return }
        tabKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 48 else { return event }
            // Tab and Shift-Tab move between the dialog's own fields, as from user name to
            // password (owner, 2026-12-08: Tab did nothing in the sign-in dialog). With no field
            // being typed in, Tab is still kept from moving focus to the page behind the dialog.
            if let editor = event.window?.firstResponder as? NSTextView, editor.isFieldEditor {
                return event
            }
            NSSound.beep()
            return nil
        }
    }

    private func removeTabKeyMonitor() {
        if let monitor = tabKeyMonitor {
            NSEvent.removeMonitor(monitor)
            tabKeyMonitor = nil
        }
    }

    // MARK: - Convenience Dialogs

    func showQuitDialog(
        onAlwaysQuit: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        showDialog {
            StandardDialog(
                header: {
                    EmptyView()
                },
                content: {
                    VStack(alignment: .leading, spacing: 20) {
                        Image("semperine-logo")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 50, height: 50)
                            .nookElevation(.raised)
                        Text("Quit Semperine?")
                            .font(NookDesign.Font.heading)
                            .foregroundStyle(AppColors.textPrimary)
                        Text("You may lose unsaved work in your tabs.")
                            .font(NookDesign.Font.label)
                            .foregroundStyle(AppColors.textSecondary)
                    }
                    .padding(10)
                },
                footer: {
                    DialogFooter(
                        leftButton: DialogButton(
                            text: "Always Quit",
                            variant: .secondary,
                            action: onAlwaysQuit
                        ),
                        rightButtons: [
                            DialogButton(
                                text: "Cancel",
                                customIcon: AnyView(KeycapLabel("esc")),
                                variant: .secondary,
                                keyboardShortcut: .escape,
                                action: closeDialog
                            ),
                            DialogButton(
                                text: "Quit",
                                iconName: "return",
                                variant: .primary,
                                keyboardShortcut: .return,
                                action: onQuit
                            ),
                        ]
                    )
                }
            )
        }
    }
}

protocol DialogPresentable: View {
    associatedtype DialogContent: View

    @ViewBuilder func dialogHeader() -> DialogHeader
    @ViewBuilder func dialogContent() -> DialogContent
    @ViewBuilder func dialogFooter() -> DialogFooter
    @ViewBuilder func dialogChrome(
        header: DialogHeader,
        content: DialogContent,
        footer: DialogFooter
    ) -> AnyView
}

extension DialogPresentable {
    @ViewBuilder
    func dialogChrome(
        header: DialogHeader,
        content: DialogContent,
        footer: DialogFooter
    ) -> AnyView {
        AnyView(
            StandardDialog(
                header: { header },
                content: { content },
                footer: { footer }
            )
        )
    }

    var body: some View {
        let header = dialogHeader()
        let content = dialogContent()
        let footer = dialogFooter()
        return dialogChrome(header: header, content: content, footer: footer)
    }
}

// MARK: - Dialog Surfaces

struct DialogCard<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(NookDesign.Spacing.xxl)
            .frame(maxWidth: NookDesign.Size.dialogMaxWidth, alignment: .leading)
            .nookFloatingSurface(in: NookDesign.Radius.shape(26))
    }
}

struct StandardDialog<Header: View, Content: View, Footer: View>: View {
    private let header: AnyView?
    private let content: Content
    private let footer: AnyView?
    private let sectionSpacing: CGFloat

    init(
        spacing: CGFloat = 32,
        @ViewBuilder header: () -> Header,
        @ViewBuilder content: () -> Content,
        @ViewBuilder footer: () -> Footer
    ) {
        let headerView = header()
        self.header = Header.self == EmptyView.self ? nil : AnyView(headerView)
        self.content = content()
        let footerView = footer()
        self.footer = Footer.self == EmptyView.self ? nil : AnyView(footerView)
        self.sectionSpacing = spacing
    }

    var body: some View {
        DialogCard {
            VStack(alignment: .leading, spacing: 25) {
                if let header {

                    header
                }

                content

                if let footer {
                    VStack(alignment: .leading, spacing: 15) {
                        //                        Divider()
                        footer
                    }
                }

            }
        }
    }

}

struct DialogHeader: View {
    @EnvironmentObject var gradientColorManager: GradientColorManager
    let icon: String
    let title: String
    let subtitle: String?

    init(icon: String, title: String, subtitle: String? = nil) {
        self.icon = icon
        self.title = title
        self.subtitle = subtitle
    }
    var body: some View {
        // A bare grey glyph over the title, as the phone's sheets: no tinted circle (owner,
        // 2026-12-13).
        VStack(alignment: .leading, spacing: NookDesign.Spacing.md) {
            Image(systemName: icon)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(NookDesign.Font.heading)
                    .foregroundStyle(.primary)

                if let subtitle = subtitle {
                    Text(subtitle)
                        .font(NookDesign.Font.bodyRegular)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(.leading)
        }
        .padding(.top, 4)
    }
}

struct DialogFooter: View {
    @Environment(\.colorScheme) var colorScheme
    @EnvironmentObject var gradientColorManager: GradientColorManager
    let leftButton: DialogButton?
    let rightButtons: [DialogButton]

    init(leftButton: DialogButton? = nil, rightButtons: [DialogButton]) {
        self.leftButton = leftButton
        self.rightButtons = rightButtons
    }

    var body: some View {
        HStack {
            if let leftButton = leftButton {
                Button(leftButton.text, action: leftButton.action)
                    .buttonStyle(
                        DialogButtonStyle(
                            variant: leftButton.variant,
                            icon: leftButton.resolvedIcon,
                            iconPosition: .trailing
                        )
                    )
                    .tint(
                        Color("plainBackgroundColor").opacity(
                            colorScheme == .light ? 0.8 : 0.4
                        )
                    )
                    .controlSize(.extraLarge)
                    .disabled(!leftButton.isEnabled)
                    .modifier(
                        OptionalKeyboardShortcut(
                            shortcut: leftButton.keyboardShortcut
                        )
                    )
            }

            Spacer()

            HStack(spacing: 8) {
                ForEach(Array(rightButtons.indices), id: \.self) { index in
                    let button = rightButtons[index]

                    Button(button.text, action: button.action)
                        .buttonStyle(
                            DialogButtonStyle(
                                variant: button.variant,
                                icon: button.resolvedIcon,
                                iconPosition: .trailing
                            )
                        )
                        .controlSize(.extraLarge)
                        .disabled(!button.isEnabled)
                        .modifier(
                            OptionalKeyboardShortcut(
                                shortcut: button.keyboardShortcut
                            )
                        )
                }
            }
        }
    }
}

struct DialogButton {
    let text: String
    let iconName: String?
    let customIcon: AnyView?
    let variant: DialogButtonStyleVariant
    let action: () -> Void
    let keyboardShortcut: KeyEquivalent?
    let shadowStyle: NookButtonStyle.ShadowStyle
    let isEnabled: Bool

    /// The resolved icon view: customIcon takes priority, then iconName as SF Symbol
    var resolvedIcon: AnyView? {
        if let customIcon { return customIcon }
        return iconName.map { AnyView(Image(systemName: $0)) }
    }

    init(
        text: String,
        iconName: String? = nil,
        customIcon: AnyView? = nil,
        variant: DialogButtonStyleVariant = .secondary,
        keyboardShortcut: KeyEquivalent? = nil,
        shadowStyle: NookButtonStyle.ShadowStyle = .subtle,
        isEnabled: Bool = true,
        action: @escaping () -> Void
    ) {
        self.text = text
        self.iconName = iconName
        self.customIcon = customIcon
        self.variant = variant
        self.action = action
        self.keyboardShortcut = keyboardShortcut
        self.shadowStyle = shadowStyle
        self.isEnabled = isEnabled
    }
}

struct OptionalKeyboardShortcut: ViewModifier {
    let shortcut: KeyEquivalent?

    func body(content: Content) -> some View {
        if let shortcut = shortcut {
            content.keyboardShortcut(shortcut, modifiers: [])
        } else {
            content
        }
    }
}

enum DialogButtonStyleVariant {
    case primary
    case secondary
    case danger
}

struct DialogButtonStyle: ButtonStyle {
    @Environment(\.nookPrivateSurfaces) private var isPrivate
    @EnvironmentObject var gradientColorManager: GradientColorManager
    var variant: DialogButtonStyleVariant = .primary
    var icon: AnyView?
    var iconPosition: IconPosition = .trailing

    enum IconPosition {
        case leading, trailing
    }


    private var backgroundColor: Color {
        switch variant {
        // The brand's blue carries the primary action (the space's highlight is a neutral grey
        // now), and the secondary sits on the same fill rows use.
        case .primary: return NookDesign.Surface.accent
        case .secondary: return NookDesign.Surface.fill(private: isPrivate)
        case .danger: return NookDesign.Surface.danger
        }
    }

    private var foregroundColor: Color {
        switch variant {
        case .primary: return .white
        case .secondary: return .primary
        case .danger: return .white
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            if iconPosition == .leading, let icon = icon {
                icon
            }

            configuration.label
                .font(NookDesign.Font.allo(14, weight: .semibold))

            if iconPosition == .trailing, let icon = icon {
                icon
            }
        }
        // A pill, as the phone's buttons.
        .padding(.horizontal, 18)
        .frame(minHeight: 40)
        .background(backgroundColor)
        .foregroundColor(foregroundColor)
        .clipShape(Capsule())
        .opacity(configuration.isPressed ? 0.8 : 1.0)
    }
}

/// A small rounded badge for displaying keyboard shortcut hints (e.g. "esc", "tab")
struct KeycapLabel: View {
    @Environment(\.nookPrivateSurfaces) private var isPrivate
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text.uppercased())
            .font(NookDesign.Font.caption)
            .fontDesign(.rounded)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(NookDesign.Surface.fill(private: isPrivate))
            .clipShape(NookDesign.Radius.shape(NookDesign.Radius.xs))
    }
}
