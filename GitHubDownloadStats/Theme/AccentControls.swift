import SwiftUI

// Controls filled with the accent, with dark text on it (since 1.4.1): macOS draws white text on the Light Mode
// amber #E8960C (2.4:1), and has no setting for it. Dark ink #1A1200 is 7.8:1 there and 10:1 on Dark Mode's #FFB020.
// Under a mid or dark accent chosen in System Settings (blue, pink, purple, graphite), the text is white as usual.

/// The standard `.borderedProminent` button with dark text on the amber fill, as in ElBee Player for Mac. Used for
/// each sheet's and the menu bar's default button. `.borderedProminent` ignores a foreground style set on the button,
/// so it's set on the label; a disabled button's text dims as the system's does.
struct AccentProminentButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button(role: configuration.role, action: configuration.trigger) { OnAccentLabel(label: configuration.label) }
            .buttonStyle(.borderedProminent)
    }

    private struct OnAccentLabel<Label: View>: View {
        let label: Label
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.appearsActive) private var appearsActive
        var body: some View {
            // In a background window the button is grey, not amber, so the system's own text colour is right.
            if Color.accentWantsDarkText && appearsActive {
                label.foregroundStyle(Color.brandOnAccent.opacity(isEnabled ? 1 : 0.5))
            } else {
                label
            }
        }
    }
}

extension PrimitiveButtonStyle where Self == AccentProminentButtonStyle {
    /// `.borderedProminent` with dark text on the amber fill: see `AccentProminentButtonStyle`.
    static var accentProminent: AccentProminentButtonStyle { AccentProminentButtonStyle() }
}

/// A segmented picker like the system's, with dark text on the selected amber segment (the system's is white).
/// Grey while the window is in the background, as the system's is. Each segment is a button, so it works with the
/// keyboard (Full Keyboard Access) and VoiceOver, which reads the selected one as selected.
struct BrandSegmentedPicker<Value: Hashable, Label: View>: View {
    let title: String
    @Binding var selection: Value
    let options: [Value]
    @ViewBuilder let label: (Value) -> Label

    @Environment(\.appearsActive) private var appearsActive
    @Environment(\.isEnabled) private var isEnabled
    @Namespace private var namespace

    init(_ title: String, selection: Binding<Value>, options: [Value], @ViewBuilder label: @escaping (Value) -> Label) {
        self.title = title
        _selection = selection
        self.options = options
        self.label = label
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selection
                Button { selection = option } label: {
                    label(option)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .foregroundStyle(textStyle(selected: isSelected))
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(appearsActive && isEnabled ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary))
                                    .matchedGeometryEffect(id: "selection", in: namespace)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(.quinary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .opacity(isEnabled ? 1 : 0.5)
        .animation(.snappy(duration: 0.2), value: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }

    private func textStyle(selected: Bool) -> AnyShapeStyle {
        guard selected, appearsActive, isEnabled else { return AnyShapeStyle(.primary) }
        return Color.accentWantsDarkText ? AnyShapeStyle(Color.brandOnAccent) : AnyShapeStyle(.white)
    }
}
