import SwiftUI

struct VideoPlaybackControls: View {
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
            HStack(spacing: 28) {
                Button {
                    model.skip(by: -10)
                } label: {
                    Label("Skip backward 10 seconds", systemImage: "gobackward.10")
                        .labelStyle(.iconOnly)
                        .font(.title2)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .disabled(!model.canSeek)

                Button {
                    model.isPlaying.toggle()
                } label: {
                    Label(model.isPlaying ? "Pause" : "Play", systemImage: model.isPlaying ? "pause.fill" : "play.fill")
                        .labelStyle(.iconOnly)
                        .font(.title)
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .disabled(!model.canPlay)

                Button {
                    model.skip(by: 10)
                } label: {
                    Label("Skip forward 10 seconds", systemImage: "goforward.10")
                        .labelStyle(.iconOnly)
                        .font(.title2)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .disabled(!model.canSeek)
            }

            VStack {
                HStack {
                    if isFullscreen || verticalEdge == nil {
                        Button(action: onClose) {
                            Label("Close", systemImage: "xmark")
                                .labelStyle(.iconOnly)
                                .font(.title3)
                                .frame(width: 28, height: 28)
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.circle)
                        .controlSize(.large)
                    }
                    Spacer()
                    Button(action: toggleFullscreen) {
                        Label(
                            isFullscreen ? "Exit fullscreen" : "Enter fullscreen",
                            systemImage: isFullscreen
                                ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
                        )
                        .labelStyle(.iconOnly)
                        .font(.title3)
                        .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .controlSize(.large)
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
        .background {
            Button(action: model.toggleControls) {
                Color.black.opacity(0.35)
                    .contentShape(Rectangle())
                    .ignoresSafeArea(isFullscreen ? .all : [])
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Hide controls")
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
                    Label("Skip backward 10 seconds", systemImage: "gobackward.10")
                        .labelStyle(.iconOnly)
                        .font(.title)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .disabled(!model.canSeek)

                Button {
                    model.isPlaying.toggle()
                } label: {
                    Label(model.isPlaying ? "Pause" : "Play", systemImage: model.isPlaying ? "pause.fill" : "play.fill")
                        .labelStyle(.iconOnly)
                        .font(.title)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .disabled(!model.canPlay)

                Button {
                    model.skip(by: 10)
                } label: {
                    Label("Skip forward 10 seconds", systemImage: "goforward.10")
                        .labelStyle(.iconOnly)
                        .font(.title)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .disabled(!model.canSeek)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Button(action: toggleFullscreen) {
                Label("Exit fullscreen", systemImage: "arrow.down.right.and.arrow.up.left")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
            }
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.roundedRectangle(radius: 16))
        .buttonSizing(.flexible)
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black)
    }
}
