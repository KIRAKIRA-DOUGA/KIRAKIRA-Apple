import AVFoundation
import SwiftUI

struct UIKitVideoPlayer: UIViewRepresentable {
    let source: AVPlayerLayer
    let isSource: Bool
    let pip: PictureInPictureCoordinator

    func makeUIView(context: Context) -> VideoPlayerUIView {
        VideoPlayerUIView(frame: .zero)
    }

    func updateUIView(_ view: VideoPlayerUIView, context: Context) {
        if isSource && pip.phase == .restoring { view.setNeedsLayout() }
        view.bind(isSource ? source : nil, pip: pip)
    }

    static func dismantleUIView(_ view: VideoPlayerUIView, coordinator: ()) {
        view.unbind()
    }
}
