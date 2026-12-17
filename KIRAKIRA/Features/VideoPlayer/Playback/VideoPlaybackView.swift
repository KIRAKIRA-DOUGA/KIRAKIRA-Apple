import AVFoundation
import Combine
import SwiftUI
import UIKit

/// Keep the presentation outside ArrangementView: changing its axis can rebuild the inline host.
struct VideoPlaybackView<Content: View>: View {
    @Environment(PictureInPictureCoordinator.self) private var pip
    @Binding private var poster: UIImage?
    private let model: VideoPlaybackModel
    @State private var fullscreenPull = VideoPullDismissal()
    @State private var isFullscreen = false
    @State private var enteredFullscreenAutomatically = false
    @State private var wasCompactLandscape = false
    @State private var manualRotation: FullscreenRotation?
    @Namespace private var namespace
    let isLandscape: Bool
    let isCompactLandscape: Bool
    private let layer: AVPlayerLayer
    private let playbackSessionID: UUID
    let onClose: () -> Void
    let danmaku: [DanmakuDTO]
    private let content: (InlineVideoPlayer) -> Content

    init(
        playback: PictureInPictureCoordinator.Playback, poster: Binding<UIImage?>, danmaku: [DanmakuDTO],
        isLandscape: Bool, isCompactLandscape: Bool,
        onClose: @escaping () -> Void, @ViewBuilder content: @escaping (InlineVideoPlayer) -> Content
    ) {
        _poster = poster
        layer = playback.layer
        playbackSessionID = playback.sessionID
        self.danmaku = danmaku
        self.isLandscape = isLandscape
        self.isCompactLandscape = isCompactLandscape
        self.onClose = onClose
        self.content = content
        model = playback.model
    }

    var body: some View {
        let surface = VideoPlaybackSurface(
            layer: layer, poster: poster, isSource: !isFullscreen, model: model, danmaku: danmaku, isFullscreen: false,
            toggleFullscreen: toggleFullscreen, onClose: onClose
        )
        content(InlineVideoPlayer(surface: surface, namespace: namespace))
            .onChange(of: isLandscape) {
                if isLandscape, manualRotation?.phase == .entering {
                    manualRotation?.phase = .presented
                    isFullscreen = true
                }
            }
            .onChange(of: isCompactLandscape, initial: true) {
                guard !isFullscreen, manualRotation == nil else { return }
                updateFullscreenLayout(isCompactLandscape: isCompactLandscape)
            }
            // The same model keeps tracking time and pending seeks in the mini player.
            .onAppear { model.start() }
            // Player/item readiness can precede the first displayable frame. Reveal once,
            // even if the shared layer is later moved between the inline and fullscreen hosts.
            .onReceive(layer.publisher(for: \.isReadyForDisplay).first(where: { $0 }).receive(on: RunLoop.main)) { _ in
                guard poster != nil else { return }
                withAnimation(.easeOut(duration: 0.18)) { poster = nil }
            }
            .onDisappear {
                if !isFullscreen, manualRotation?.phase == .entering { manualRotation = nil }
            }
            .fullScreenCover(isPresented: $isFullscreen, onDismiss: fullscreenDidDismiss) { [pip] in
                VideoPlaybackSurface(
                    layer: layer, poster: poster, isSource: isFullscreen, model: model, danmaku: danmaku, isFullscreen: true,
                    toggleFullscreen: toggleFullscreen,
                    onClose: toggleFullscreen
                )
                // Catalyst can host the cover in a separate window without the detail's environment.
                .environment(pip)
                .background(.black)
                .modifier(FullscreenPullPresentation(pull: fullscreenPull, sessionID: playbackSessionID))
                // The inline host is empty while its only player layer is here.
                .background(.black)
                .persistentSystemOverlays(.hidden)
                .toolbarVisibility(.hidden, for: .statusBar)
                .toolbarColorScheme(.dark, for: .statusBar)
                .navigationTransition(.zoom(sourceID: "playbackview", in: namespace))
                .modifier(
                    VideoPlaybackGeometryObserver { isLandscape, isCompactLandscape in
                        guard isFullscreen else { return }
                        if !isLandscape, manualRotation?.phase == .exiting {
                            wasCompactLandscape = false
                            isFullscreen = false
                            return
                        }
                        updateFullscreenLayout(isCompactLandscape: isCompactLandscape)
                    })
            }
    }

    private func toggleFullscreen() {
        guard manualRotation == nil || manualRotation?.phase == .presented else { return }
        model.isScrubbing = false
        model.showControls()
        enteredFullscreenAutomatically = false

        // Zoom temporarily restricts the scene to its current orientation. Start it from the
        // first layout change of the requested rotation, not before or after the rotation.
        if isFullscreen {
            fullscreenPull.finishFullscreenZoom()
            if let rotation = manualRotation, let scene = rotation.scene,
                scene.effectiveGeometry.interfaceOrientation.isLandscape {
                rotation.phase = .exiting
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { _ in
                    guard manualRotation === rotation, rotation.phase == .exiting else { return }
                    isFullscreen = false
                }
            } else {
                isFullscreen = false
            }
        } else if UIDevice.current.userInterfaceIdiom == .phone, !isLandscape,
            let host = layer.superlayer?.delegate as? VideoPlayerUIView,
            let scene = host.window?.windowScene, scene.effectiveGeometry.interfaceOrientation == .portrait {
            let rotation = FullscreenRotation(scene: scene)
            manualRotation = rotation
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscape)) { _ in
                guard manualRotation === rotation, rotation.phase == .entering else { return }
                manualRotation = nil
                isFullscreen = true
            }
        } else {
            isFullscreen = true
        }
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
        // Interactive dismissal bypasses the button. Restore only once it has committed.
        if let rotation = manualRotation, rotation.phase == .presented,
            let scene = rotation.scene, scene.effectiveGeometry.interfaceOrientation.isLandscape {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait))
        }
        manualRotation = nil
        enteredFullscreenAutomatically = false
        model.showControls()
    }
}

struct InlineVideoPlayer: View {
    let surface: VideoPlaybackSurface
    let namespace: Namespace.ID

    var body: some View {
        surface.matchedTransitionSource(id: "playbackview", in: namespace)
    }
}

/// One request identity per presentation, so late errors cannot affect the next one.
@MainActor
private final class FullscreenRotation {
    enum Phase { case entering, presented, exiting }
    weak var scene: UIWindowScene?
    var phase: Phase = .entering

    init(scene: UIWindowScene) {
        self.scene = scene
    }
}
