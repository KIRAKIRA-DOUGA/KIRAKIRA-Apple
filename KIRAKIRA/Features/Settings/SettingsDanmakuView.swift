import SwiftUI

struct SettingsDanmakuView: View {
    var title: LocalizedStringResource = .settingsDanmaku
    @AppSetting(\.danmakuVisible) private var visible
    @AppSetting(\.danmakuScale) private var scale
    @AppSetting(\.danmakuOpacity) private var opacity
    @AppSetting(\.danmakuSpeed) private var speed
    @AppSetting(\.danmakuRegion) private var region
    @AppSetting(\.danmakuRTL) private var rtl
    @AppSetting(\.danmakuLTR) private var ltr
    @AppSetting(\.danmakuTop) private var top
    @AppSetting(\.danmakuBottom) private var bottom
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Form {
            Section {
                preview
                    .listRowInsets(.all, 0)
                    .listRowSeparator(.hidden, edges: .bottom)

                Toggle(isOn: $visible) {
                    Label(.danmakuVisible, systemImage: "text.bubble")
                }
            }
            .tint(.accent)
            Section {
                slider(
                    .settingsDanmakuOpacity, systemImage: "circle.lefthalf.filled", value: $opacity,
                    range: 0.1...1, step: 0.05, label: opacity.formatted(.percent))
                slider(
                    .settingsDanmakuSize, systemImage: "textformat.size", value: $scale,
                    range: 0.5...2, step: 0.05, label: scale.formatted(.percent))
                slider(
                    .danmakuRegion, systemImage: "rectangle.dashed",
                    value: Binding(get: { Double(region) }, set: { region = Int($0.rounded()) }),
                    range: 25...100, step: 25, label: (Double(region) / 100).formatted(.percent))
                slider(
                    .settingsDanmakuSpeed, systemImage: "speedometer", value: $speed, range: 0.5...2, step: 0.1,
                    label: speed.formatted(.number.precision(.fractionLength(1))) + "×")
            }
            .disabled(!visible)
            Section(.danmakuModes) {
                Toggle(isOn: $rtl) { Label(.danmakuScroll, systemImage: "arrow.left") }
                Toggle(isOn: $top) { Label(.danmakuTop, systemImage: "arrow.up.to.line") }
                Toggle(isOn: $bottom) { Label(.danmakuBottom, systemImage: "arrow.down.to.line") }
                Toggle(isOn: $ltr) { Label(.danmakuReverse, systemImage: "arrow.right") }
            }
            .tint(.accent)
            .disabled(!visible)
        }
        .scrollContentBackground(.hidden)
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .navigationTitle(title)
    }

    private var preview: some View {
        Color.clear
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                Image("SampleLandscape")
                    .resizable()
                    .scaledToFill()

                DanmakuOverlay(items: Self.samples, source: .preview(reduceMotion: reduceMotion))
            }
            .clipped()
            .accessibilityHidden(true)
    }

    private func slider(
        _ title: LocalizedStringResource, systemImage: String, value: Binding<Double>,
        range: ClosedRange<Double>, step: Double, label: String
    ) -> some View {
        VStack {
            LabeledContent {
                Text(verbatim: label).monospacedDigit()
            } label: {
                Label(title, systemImage: systemImage)
            }
            .accessibilityHidden(true)
            Slider(value: value, in: range, step: step) { Text(title) }.accessibilityValue(label)
        }
    }

    private static var samples: [DanmakuDTO] {
        [DanmakuPosition.rtl, .bottom, .top, .ltr].map {
            DanmakuDTO(
                _id: $0.rawValue, text: String(localized: .settingsDanmakuSample), color: "#FFFFFF",
                fontSize: .medium, mode: $0, time: 0, enableRainbow: false)
        }
    }
}

#Preview { SettingsDanmakuView() }
