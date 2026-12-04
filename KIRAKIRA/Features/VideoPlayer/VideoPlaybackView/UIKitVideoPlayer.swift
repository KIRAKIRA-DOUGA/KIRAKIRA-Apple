import AVFoundation
import SwiftUI

struct UIKitVideoPlayer: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> VideoPlayerUIView {
        let view = VideoPlayerUIView(frame: .zero)
        view.player = player
        return view
    }

    func updateUIView(_ uiView: VideoPlayerUIView, context: Context) {
        uiView.player = player
    }

    static func dismantleUIView(_ uiView: VideoPlayerUIView, coordinator: ()) {
        uiView.player = nil
    }
}
