import SwiftUI

struct VideoPlaybackTimeline: View {
    @Binding var progress: Double
    @Binding var isScrubbing: Bool
    let elapsedText: String
    let remainingText: String
    let duration: Double?
    let canSeek: Bool
    var height: CGFloat = 32

    var body: some View {
        HStack(spacing: 8) {
            Text(elapsedText)
                .foregroundStyle(.secondary)
                .accessibilityLabel(.videoPlaybackElapsedTime)
                .accessibilityValue(elapsedText)
            Slider(value: $progress, in: 0...1) { editing in
                isScrubbing = editing
            }
            // SwiftUI forwards hidden thumbs to setSliderStyle:, which throws in the Mac idiom.
            #if !targetEnvironment(macCatalyst)
            .sliderThumbVisibility(.hidden)
            .tint(.white)
            #endif
            .accessibilityLabel(.videoPlaybackPosition)
            .accessibilityValue(elapsedText)
            .accessibilityAdjustableAction { direction in
                guard canSeek, let duration, duration > 0 else { return }
                switch direction {
                case .increment: progress = min(progress + 5 / duration, 1)
                case .decrement: progress = max(progress - 5 / duration, 0)
                @unknown default: break
                }
            }
            .disabled(!canSeek)
            .opacity(canSeek ? 1 : 0.5)
            Text(remainingText)
                .foregroundStyle(.secondary)
                .accessibilityLabel(.videoPlaybackRemainingTime)
                .accessibilityValue(remainingText)
        }
        .font(.caption)
        .monospacedDigit()
        .padding(.horizontal, 12)
        .frame(height: height)
        .glassEffect(.regular.interactive(), in: .capsule)
        .onDisappear { isScrubbing = false }
    }
}
