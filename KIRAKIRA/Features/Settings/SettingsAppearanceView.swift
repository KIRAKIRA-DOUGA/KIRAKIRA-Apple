import SwiftUI

struct SettingsAppearanceView: View {
    @AppSetting(\.videoDisplayStyle) private var videoDisplayStyle
    @AppSetting(\.globalColorScheme) private var globalColorScheme

    var body: some View {
        Form {
            Section(header: Text(.settingsAppearanceColorScheme)) {
                Picker(.settingsAppearanceColorScheme, selection: $globalColorScheme) {
                    Text(.settingsAppearanceColorSchemeAuto).tag(GlobalColorScheme.auto)
                    Image(systemName: "sun.max.fill")
                        .accessibilityLabel(.settingsAppearanceColorSchemeLight)
                        .tag(GlobalColorScheme.light)
                    Image(systemName: "moon.fill")
                        .accessibilityLabel(.settingsAppearanceColorSchemeDark)
                        .tag(GlobalColorScheme.dark)
                }
                .modifier(RawListPickerViewModifier())
            }.listRowBackground(Color.clear)

            Section(header: Text(.settingsAppearanceVideoDisplayStyle)) {
                Picker(.settingsAppearanceVideoDisplayStyle, selection: $videoDisplayStyle) {
                    Image(systemName: "rectangle.fill")
                        .accessibilityLabel(ViewStyle.card.displayName)
                        .tag(ViewStyle.card)
                    Image(systemName: "rectangle.grid.1x3.fill")
                        .accessibilityLabel(ViewStyle.row.displayName)
                        .tag(ViewStyle.row)
                    Image(systemName: "square.grid.2x2.fill")
                        .accessibilityLabel(ViewStyle.smallCard.displayName)
                        .tag(ViewStyle.smallCard)
                }
                .modifier(RawListPickerViewModifier())
            }.listRowBackground(Color.clear)
        }
        .formStyle(.grouped)
        .navigationTitle(.settingsAppearance)
    }
}

private struct RawListPickerViewModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .pickerStyle(.segmented)
            .controlSize(.large)
            .listRowInsets(.all, 0)
    }
}

#Preview {
    SettingsAppearanceView()
}
