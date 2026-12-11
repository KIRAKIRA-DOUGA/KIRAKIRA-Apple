import SwiftUI

struct VideoPlaybackControls: View {
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.toolbarVerticalEdge) private var verticalEdge
    @Environment(\.overlayArrangementZIndex) private var overlayZIndex
    @Bindable var model: VideoPlaybackModel
    let isFullscreen: Bool
    let toggleFullscreen: () -> Void
    let onClose: () -> Void

    private var isTabletopDeck: Bool {
        isFullscreen && overlayZIndex == 0
    }

    var body: some View {
        Group {
            if isTabletopDeck {
                tabletopControls
            } else {
                overlayControls
                    .opacity(model.controlsVisible ? 1 : 0)
                    .allowsHitTesting(model.controlsVisible)
                    .accessibilityHidden(!model.controlsVisible)
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private var overlayControls: some View {
        ZStack {
            HStack(spacing: 16) {
                Button {
                    model.skip(by: -10)
                } label: {
                    Label(.videoPlaybackSkipBackward, systemImage: "gobackward.10")
                        .labelStyle(.iconOnly)
                        .font(.title3)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(width: 48, height: 48)
                .disabled(!model.canSeek)

                Button {
                    model.isPlaying.toggle()
                } label: {
                    Label(
                        model.isPlaying ? .videoPlaybackPause : .videoPlaybackPlay,
                        systemImage: model.isPlaying ? "pause.fill" : "play.fill"
                    )
                    .labelStyle(.iconOnly)
                    .font(.title)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(width: 56, height: 56)
                .disabled(!model.canPlay)

                Button {
                    model.skip(by: 10)
                } label: {
                    Label(.videoPlaybackSkipForward, systemImage: "goforward.10")
                        .labelStyle(.iconOnly)
                        .font(.title3)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(width: 48, height: 48)
                .disabled(!model.canSeek)
            }

            VStack {
                HStack {
                    if isFullscreen || verticalEdge == nil {
                        Button(action: onClose) {
                            Label(.close, systemImage: "xmark")
                                .labelStyle(.iconOnly)
                                .font(.body)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .frame(width: 44, height: 44)
                    }
                    Spacer()
                    Button(action: toggleFullscreen) {
                        Label(
                            isFullscreen ? .videoPlaybackExitFullscreen : .videoPlaybackEnterFullscreen,
                            systemImage: isFullscreen
                                ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
                        )
                        .labelStyle(.iconOnly)
                        .font(.body)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .frame(width: 44, height: 44)
                }
                Spacer()
                VideoPlaybackTimeline(
                    progress: $model.progress,
                    isScrubbing: $model.isScrubbing,
                    elapsedText: model.elapsedText,
                    remainingText: model.remainingText,
                    duration: model.duration,
                    canSeek: model.canSeek
                )
            }
            .padding(12)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .buttonSizing(.flexible)
        .background {
            Button(action: model.toggleControls) {
                Color.black.opacity(0.35)
                    .contentShape(Rectangle())
                    .ignoresSafeArea(isFullscreen ? .all : [])
            }
            .buttonStyle(.plain)
            .accessibilityLabel(.videoPlaybackHideControls)
            .accessibilityHidden(voiceOverEnabled)
        }
    }

    private var tabletopControls: some View {
        VStack(spacing: 12) {
            VideoPlaybackTimeline(
                progress: $model.progress,
                isScrubbing: $model.isScrubbing,
                elapsedText: model.elapsedText,
                remainingText: model.remainingText,
                duration: model.duration,
                canSeek: model.canSeek,
                height: 44
            )

            HStack(spacing: 12) {
                Button {
                    model.skip(by: -10)
                } label: {
                    Label(.videoPlaybackSkipBackward, systemImage: "gobackward.10")
                        .labelStyle(.iconOnly)
                        .font(.title)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .disabled(!model.canSeek)

                Button {
                    model.isPlaying.toggle()
                } label: {
                    Label(
                        model.isPlaying ? .videoPlaybackPause : .videoPlaybackPlay,
                        systemImage: model.isPlaying ? "pause.fill" : "play.fill"
                    )
                    .labelStyle(.iconOnly)
                    .font(.title)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .disabled(!model.canPlay)

                Button {
                    model.skip(by: 10)
                } label: {
                    Label(.videoPlaybackSkipForward, systemImage: "goforward.10")
                        .labelStyle(.iconOnly)
                        .font(.title)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .disabled(!model.canSeek)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Button(action: toggleFullscreen) {
                Label(.videoPlaybackExitFullscreen, systemImage: "arrow.down.right.and.arrow.up.left")
                    .font(.headline)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(height: 52)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.roundedRectangle(radius: 16))
        .buttonSizing(.flexible)
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black)
    }
}
