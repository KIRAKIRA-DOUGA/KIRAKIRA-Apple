import SwiftUI

struct VideoPlaybackTimeline: View {
    @Bindable var model: VideoPlaybackModel

    var body: some View {
        let elapsedText = model.elapsedText
        let remainingText = model.remainingText
        HStack(spacing: 8) {
            Text(elapsedText)
                .foregroundStyle(.secondary)
                .accessibilityLabel(.videoPlaybackElapsedTime)
                .accessibilityValue(elapsedText)
            Slider(value: $model.progress, in: 0...1) { editing in
                model.isScrubbing = editing
            }
            // SwiftUI forwards hidden thumbs to setSliderStyle:, which throws in the Mac idiom.
            #if !targetEnvironment(macCatalyst)
                .sliderThumbVisibility(.hidden)
                .tint(.white)
            #endif
            .accessibilityLabel(.videoPlaybackPosition)
            .accessibilityValue(elapsedText)
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: model.skip(by: 5)
                case .decrement: model.skip(by: -5)
                @unknown default: break
                }
            }
            .disabled(!model.canSeek)
            .opacity(model.canSeek ? 1 : 0.5)
            Text(remainingText)
                .foregroundStyle(.secondary)
                .accessibilityLabel(.videoPlaybackRemainingTime)
                .accessibilityValue(remainingText)
        }
        .font(.caption)
        .monospacedDigit()
        .padding(.horizontal, 12)
        .frame(height: 44)
        .glassEffect(.regular.interactive(), in: .capsule)
        .onDisappear { model.isScrubbing = false }
    }
}
