import SwiftUI

struct SettingsDanmakuView: View {
    var title: LocalizedStringResource = .settingsDanmaku
    var showsPreview = true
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
            if showsPreview {
                Section {
                    preview
                        .listRowInsets(.all, 0)
                        .listRowSeparator(.hidden, edges: .bottom)

                    Toggle(isOn: $visible) {
                        Label(.danmakuVisible, systemImage: "text.bubble")
                    }
                }
                .tint(.accent)
            }
            Section {
                slider(
                    .settingsDanmakuOpacity, systemImage: "circle.lefthalf.filled",
                    value: rounded($opacity, factor: 100), range: 0.1...1,
                    label: opacity.formatted(.percent.precision(.fractionLength(0))))
                slider(
                    .settingsDanmakuSize, systemImage: "textformat.size",
                    value: $scale, range: 0.5...2, snap: 1, factor: 100,
                    label: scale.formatted(.percent.precision(.fractionLength(0))))
                slider(
                    .danmakuRegion, systemImage: "rectangle.dashed",
                    value: Binding(get: { Double(region) }, set: { region = Int($0.rounded()) }),
                    range: 25...100, step: 25, label: (Double(region) / 100).formatted(.percent))
                slider(
                    .settingsDanmakuSpeed, systemImage: "speedometer",
                    value: $speed, range: 0.5...2, snap: 1, factor: 10,
                    label: speed.formatted(.number.precision(.fractionLength(1))) + "×")
            }
            .disabled(showsPreview && !visible)
            Section(.danmakuModes) {
                Toggle(isOn: $rtl) { Label(.danmakuScroll, systemImage: "arrow.left") }
                Toggle(isOn: $top) { Label(.danmakuTop, systemImage: "arrow.up.to.line") }
                Toggle(isOn: $bottom) { Label(.danmakuBottom, systemImage: "arrow.down.to.line") }
                Toggle(isOn: $ltr) { Label(.danmakuReverse, systemImage: "arrow.right") }
            }
            .tint(.accent)
            .disabled(showsPreview && !visible)
        }
        .scrollContentBackground(.hidden)
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .navigationTitle(title)
    }

    private var previewStyle: DanmakuStyle {
        var modes: Set<DanmakuPosition> = []
        if rtl { modes.insert(.rtl) }
        if ltr { modes.insert(.ltr) }
        if top { modes.insert(.top) }
        if bottom { modes.insert(.bottom) }
        return DanmakuStyle(scale: scale, speed: speed, region: region, modes: modes)
    }

    private var preview: some View {
        Color.clear
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                Image("SampleLandscape")
                    .resizable()
                    .scaledToFill()

                if visible {
                    DanmakuOverlay(
                        items: Self.samples,
                        source: .preview(style: previewStyle, opacity: opacity, reduceMotion: reduceMotion))
                }
            }
            .clipped()
            .accessibilityHidden(true)
    }

    private func slider(
        _ title: LocalizedStringResource, systemImage: String, value: Binding<Double>,
        range: ClosedRange<Double>, step: Double? = nil, snap: Double? = nil,
        factor: Double? = nil, label: String
    ) -> some View {
        VStack {
            LabeledContent {
                Text(verbatim: label).monospacedDigit()
            } label: {
                Label(title, systemImage: systemImage)
            }
            .accessibilityHidden(true)
            Group {
                if let step {
                    Slider(value: value, in: range, step: step) { Text(title) }
                        .accessibilityValue(label)
                } else if let snap {
                    SnapSlider(
                        value: value, range: range, snap: snap, factor: factor ?? 100,
                        title: title, accessibilityValue: label)
                } else {
                    Slider(value: value, in: range) {
                        Text(title)
                    }
                    .accessibilityValue(label)
                }
            }
        }
    }

    private func rounded(_ binding: Binding<Double>, factor: Double) -> Binding<Double> {
        Binding(
            get: { binding.wrappedValue },
            set: {
                let value = ($0 * factor).rounded() / factor
                if binding.wrappedValue != value {
                    binding.wrappedValue = value
                }
            }
        )
    }

    private static let samples: [DanmakuDTO] = [DanmakuPosition.rtl, .bottom, .top, .ltr].map {
        DanmakuDTO(
            _id: $0.rawValue, text: String(localized: .settingsDanmakuSample), color: "#FFFFFF",
            fontSize: .medium, mode: $0, time: 0, enableRainbow: false)
    }
}

private struct SnapSlider: UIViewRepresentable {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let snap: Double
    let factor: Double
    let title: LocalizedStringResource
    let accessibilityValue: String

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> UISlider {
        let slider = UISlider()
        slider.minimumValue = 0
        slider.maximumValue = 1
        slider.trackConfiguration = trackConfiguration
        slider.value = normalized(value)
        slider.addTarget(context.coordinator, action: #selector(Coordinator.valueChanged(_:)), for: .valueChanged)
        return slider
    }

    func updateUIView(_ uiView: UISlider, context: Context) {
        context.coordinator.parent = self
        uiView.isEnabled = context.environment.isEnabled
        uiView.accessibilityLabel = String(localized: title)
        uiView.accessibilityValue = accessibilityValue
        if uiView.trackConfiguration != trackConfiguration {
            uiView.trackConfiguration = trackConfiguration
        }
        if !uiView.isTracking {
            let target = normalized(value)
            if abs(uiView.value - target) > 0.0001 {
                uiView.value = target
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UISlider, context: Context) -> CGSize? {
        let intrinsic = uiView.intrinsicContentSize
        return CGSize(width: proposal.width ?? intrinsic.width, height: intrinsic.height)
    }

    private var trackConfiguration: UISlider.TrackConfiguration {
        UISlider.TrackConfiguration(allowsTickValuesOnly: false, ticks: [.init(position: normalized(snap))])
    }

    private func normalized(_ v: Double) -> Float {
        Float((v - range.lowerBound) / (range.upperBound - range.lowerBound))
    }

    final class Coordinator: NSObject {
        var parent: SnapSlider

        init(parent: SnapSlider) {
            self.parent = parent
        }

        @objc func valueChanged(_ sender: UISlider) {
            let span = parent.range.upperBound - parent.range.lowerBound
            let raw = parent.range.lowerBound + Double(sender.value) * span
            let rounded = (raw * parent.factor).rounded() / parent.factor
            if parent.value != rounded {
                parent.value = rounded
            }
        }
    }
}

#Preview { SettingsDanmakuView() }
