import AVFoundation
import SwiftUI

struct VideoPlaybackView: View {
    @State private var model: VideoPlaybackModel
    @State private var isFullscreen = false
    @State private var enteredFullscreenAutomatically = false
    @State private var wasCompactLandscape = false
    @Namespace private var namespace
    let isCompactLandscape: Bool
    let onClose: () -> Void

    init(player: AVPlayer, isCompactLandscape: Bool, onClose: @escaping () -> Void) {
        self.isCompactLandscape = isCompactLandscape
        self.onClose = onClose
        model = VideoPlaybackModel(player: player)
    }

    var body: some View {
        VideoPlaybackSurface(
            model: model, isFullscreen: false, toggleFullscreen: toggleFullscreen, onClose: onClose
        )
        .matchedTransitionSource(id: "playbackview", in: namespace)
        .onChange(of: isCompactLandscape, initial: true) {
            guard !isFullscreen else { return }
            updateFullscreenLayout(isCompactLandscape: isCompactLandscape)
        }
        .onAppear { model.start() }
        .onDisappear {
            if !isFullscreen { model.stop() }
        }
        .fullScreenCover(isPresented: $isFullscreen, onDismiss: fullscreenDidDismiss) {
            VideoPlaybackSurface(
                model: model, isFullscreen: true, toggleFullscreen: toggleFullscreen, onClose: toggleFullscreen
            )
            .background(.black)
            .persistentSystemOverlays(.hidden)
            .toolbarVisibility(.hidden, for: .statusBar)
            .toolbarColorScheme(.dark, for: .statusBar)
            .navigationTransition(.zoom(sourceID: "playbackview", in: namespace))
            .modifier(
                VideoPlaybackGeometryObserver { _, isCompactLandscape in
                    guard isFullscreen else { return }
                    updateFullscreenLayout(isCompactLandscape: isCompactLandscape)
                })
        }
    }

    private func toggleFullscreen() {
        model.isScrubbing = false
        model.showControls()
        enteredFullscreenAutomatically = false
        isFullscreen.toggle()
    }

    private func updateFullscreenLayout(isCompactLandscape: Bool) {
        guard wasCompactLandscape != isCompactLandscape else { return }
        wasCompactLandscape = isCompactLandscape
        if isCompactLandscape && !isFullscreen {
            model.isScrubbing = false
            model.showControls()
            enteredFullscreenAutomatically = true
            isFullscreen = true
        } else if !isCompactLandscape && enteredFullscreenAutomatically {
            enteredFullscreenAutomatically = false
            isFullscreen = false
        }
    }

    private func fullscreenDidDismiss() {
        enteredFullscreenAutomatically = false
        model.showControls()
    }
}
