import AVFoundation
import SwiftUI

struct VideoPlaybackSurface: View {
    @AppSetting(\.danmakuVisible) private var danmakuVisible
    @Environment(VideoPullDismissal.self) private var pull
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(PictureInPictureCoordinator.self) private var pip
    let layer: AVPlayerLayer
    let poster: UIImage?
    let isSource: Bool
    let model: VideoPlaybackModel
    let danmaku: [DanmakuDTO]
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
                    if isSource {
                        controlsOverlay
                    }
                }
            }
        }
        .animation(.easeInOut, value: model.controlsVisible)
        .onChange(of: voiceOverEnabled, initial: true) { model.voiceOverEnabled = voiceOverEnabled }
    }

    private var controlsOverlay: some View {
        VideoPlaybackControls(
            danmakuVisible: $danmakuVisible,
            model: model, isFullscreen: isFullscreen, toggleFullscreen: toggleFullscreen, onClose: onClose
        )
    }

    private var videoLayer: some View {
        ZStack {
            UIKitVideoPlayer(source: layer, isSource: isSource, pip: pip)
                .overlay {
                    if isSource, let poster {
                        VideoPoster(image: poster)
                            .transition(.opacity)
                    }
                }
                .overlay {
                    if isSource && pip.phase == .inline && !pip.detached {
                        DanmakuOverlay(items: danmaku, source: .playback(model))
                    }
                }
                .accessibilityHidden(true)
                .ignoresSafeArea(isFullscreen ? .all : [])
            Button(action: model.toggleControls) {
                Color.clear.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .ignoresSafeArea(isFullscreen ? .all : [])
            .accessibilityLabel(model.controlsVisible ? .videoPlaybackHideControls : .videoPlaybackShowControls)
            .accessibilityHidden(model.controlsVisible && voiceOverEnabled)
            .gesture(
                VideoPullGesture(
                    pull: pull, reduceMotion: reduceMotion,
                    enabled: isSource && !model.isScrubbing && !pip.transitioning, onCommit: onClose
                )
            )
            .onChange(of: isSource && !model.isScrubbing && !pip.transitioning) { pull.cancel() }
            .onDisappear { pull.cancel() }
        }
    }
}

/// Match the card's 16:9 artwork without extending it into the status bar or letterbox.
struct VideoPoster: View {
    let image: UIImage

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .aspectRatio(16 / 9, contentMode: .fit)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
