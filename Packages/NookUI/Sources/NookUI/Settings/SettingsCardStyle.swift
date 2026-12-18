// Licensed under GPL-3.0. See LICENSE.
import SwiftUI
import NookDesign

// The Mac's Settings in the phone's manner (owner, 2026-12-12: "a new coat of paint, much more
// polished and clean"): each Section is a rounded card on the sheet ground, its header a quiet
// label above it and its footer a short note below, rows at an even height with hairlines
// between them, the page a readable column rather than the window's full width.

extension View {
    /// The settings form's look: cards on the Mac, the system's grouped form on the phone.
    @ViewBuilder
    public func settingsForm() -> some View {
        #if os(macOS)
        formStyle(SettingsCardFormStyle())
            .toggleStyle(SettingsRowToggleStyle())
            .labeledContentStyle(SettingsRowLabeledContentStyle())
            .buttonStyle(SettingsPillButtonStyle())
        #else
        formStyle(.grouped)
        #endif
    }
}

#if os(macOS)
public struct SettingsCardFormStyle: FormStyle {
    public init() {}

    /// Wide enough for a label and a menu side by side; wider only spreads them apart.
    private let column: CGFloat = 620

    public func makeBody(configuration: Configuration) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NookDesign.Spacing.xxxl) {
                ForEach(sections: configuration.content) { section in
                    SettingsCard(section: section)
                }
            }
            .frame(maxWidth: column)
            .padding(.horizontal, NookDesign.Spacing.xxxl + NookDesign.Spacing.md)
            .padding(.top, NookDesign.Spacing.xl)
            .padding(.bottom, NookDesign.Spacing.xxxl + NookDesign.Spacing.md)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.automatic)
    }
}

private struct SettingsCard: View {
    let section: SectionConfiguration

    var body: some View {
        VStack(alignment: .leading, spacing: NookDesign.Spacing.md) {
            // As the phone's cards (owner, 2026-12-13: like mobile, the Aave manner): a quiet grey
            // name over a chunky borderless card, tall rows in the tabs' type.
            if !section.header.isEmpty {
                Group { section.header }
                    .font(NookDesign.Font.allo(13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .textCase(nil)
                    .padding(.horizontal, NookDesign.Spacing.xl)
            }
            if !section.content.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(section.content) { row in
                        if row.id != section.content.first?.id {
                            Rectangle()
                                .fill(NookDesign.Surface.hairline)
                                .frame(height: 0.5)
                                .padding(.horizontal, NookDesign.Spacing.xl)
                        }
                        row
                            .font(NookDesign.Tab.font)
                            .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                            .padding(.horizontal, NookDesign.Spacing.xl)
                            .padding(.vertical, NookDesign.Spacing.sm)
                    }
                }
                .background(NookDesign.Surface.raised, in: NookDesign.Radius.shape(NookDesign.Radius.xl))
            }
            if !section.footer.isEmpty {
                Group { section.footer }
                    .font(NookDesign.Font.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, NookDesign.Spacing.xl)
            }
        }
    }
}


/// The label at the left, the switch at the right edge of the row.
public struct SettingsRowToggleStyle: ToggleStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: NookDesign.Spacing.lg) {
            configuration.label
                .frame(maxWidth: .infinity, alignment: .leading)
            // The phone's drawn switch in the accent, lit even when the window is not in front.
            Toggle("", isOn: configuration.$isOn)
                .labelsHidden()
                .toggleStyle(NookSwitchToggleStyle(tint: NookDesign.Surface.accent))
        }
        .contentShape(Rectangle())
    }
}

/// The label at the left, its value or control at the right edge.
public struct SettingsRowLabeledContentStyle: LabeledContentStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: NookDesign.Spacing.lg) {
            configuration.label
                .frame(maxWidth: .infinity, alignment: .leading)
            configuration.content
                .fixedSize()
        }
    }
}

#endif

/// A menu row: the title at the left, the choice at the right, as the phone's rows read.
public struct SettingsMenuRow<Value: Hashable, Options: View>: View {
    let title: String
    @Binding var selection: Value
    @ViewBuilder let options: Options

    public init(_ title: String, selection: Binding<Value>, @ViewBuilder options: () -> Options) {
        self.title = title
        self._selection = selection
        self.options = options()
    }

    public var body: some View {
        LabeledContent(title) {
            Picker(title, selection: $selection) { options }
                .settingsMenuPill()
        }
    }
}

public extension View {
    /// A settings menu as a soft pill, like the row buttons, in place of AppKit's grey popup bezel.
    func settingsMenuPill() -> some View { modifier(SettingsMenuPill()) }
}

private struct SettingsMenuPill: ViewModifier {
    @State private var isHovering = false

    func body(content: Content) -> some View {
        #if os(macOS)
        content
            .labelsHidden()
            .pickerStyle(.menu)
            .buttonStyle(.borderless)
            .menuIndicator(.visible)
            .font(NookDesign.Font.allo(13, weight: .semibold))
            .fixedSize()
            .padding(.leading, 10)
            .padding(.trailing, 6)
            .frame(height: 30)
            .background(isHovering ? NookDesign.Surface.fillPressed : NookDesign.Surface.fill, in: Capsule())
            .contentShape(Capsule())
            .onHover { isHovering = $0 }
        #else
        // The phone's Form draws its own menu row.
        content.labelsHidden().pickerStyle(.menu)
        #endif
    }
}

/// A row's small icon action (Add Search Engine) as a round filled button.
public struct SettingsCircleButtonStyle: ButtonStyle {
    public init() {}
    @Environment(\.isEnabled) private var isEnabled

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.primary)
            .frame(width: 30, height: 30)
            .background(configuration.isPressed ? NookDesign.Surface.fillPressed : NookDesign.Surface.fill, in: Circle())
            .contentShape(Circle())
            .opacity(isEnabled ? 1 : 0.45)
    }
}

/// A row's button as a soft pill, like the phone's, in place of AppKit's grey bezel; a
/// destructive one reads in red.
public struct SettingsPillButtonStyle: ButtonStyle {
    /// The one action a surface asks for, in the accent, as dialogs' primary button.
    var prominent = false
    public init(prominent: Bool = false) { self.prominent = prominent }
    @Environment(\.isEnabled) private var isEnabled

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(NookDesign.Font.allo(13, weight: .semibold))
            .foregroundStyle(prominent ? AnyShapeStyle(Color.white)
                             : configuration.role == .destructive ? AnyShapeStyle(NookDesign.Surface.danger) : AnyShapeStyle(.primary))
            .padding(.horizontal, 14)
            .frame(height: 30)
            .background(prominent ? AnyShapeStyle(NookDesign.Surface.accent.opacity(configuration.isPressed ? 0.8 : 1))
                        : AnyShapeStyle(configuration.isPressed ? NookDesign.Surface.fillPressed : NookDesign.Surface.fill), in: Capsule())
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.45)
    }
}
