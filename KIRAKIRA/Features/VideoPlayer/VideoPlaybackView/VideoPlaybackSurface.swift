import SwiftUI

struct VideoPlaybackSurface: View {
    let model: VideoPlaybackModel
    let isFullscreen: Bool
    let toggleFullscreen: () -> Void
    let onClose: () -> Void
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled

    var body: some View {
        Group {
            if isFullscreen {
                ArrangementView {
                    controlsOverlay
                        .overlayArrangementEdge(.bottom)
                } secondary: {
                    videoLayer
                }
                .arrangementViewStyle(.overlay.axes(.vertical))
            } else {
                ZStack {
                    videoLayer
                    controlsOverlay
                }
            }
        }
        .animation(.easeInOut, value: model.controlsVisible)
        .onChange(of: voiceOverEnabled, initial: true) { model.voiceOverEnabled = voiceOverEnabled }
    }

    private var controlsOverlay: some View {
        VideoPlaybackControls(
            model: model, isFullscreen: isFullscreen, toggleFullscreen: toggleFullscreen, onClose: onClose
        )
    }

    private var videoLayer: some View {
        ZStack {
            UIKitVideoPlayer(player: model.player)
                .accessibilityHidden(true)
                .ignoresSafeArea(isFullscreen ? .all : [])
            Button(action: model.toggleControls) {
                Color.clear.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.controlsVisible ? "Hide controls" : "Show controls")
            .accessibilityHidden(model.controlsVisible)
        }
    }
}
