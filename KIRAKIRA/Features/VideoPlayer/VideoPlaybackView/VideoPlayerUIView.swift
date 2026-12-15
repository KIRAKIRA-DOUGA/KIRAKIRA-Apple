import AVFoundation
import UIKit

/// The inline, full-screen and floating hosts share one AVKit source.
final class VideoPlayerUIView: UIView {
    private weak var source: AVPlayerLayer?
    private weak var pip: PictureInPictureCoordinator?
    private var pendingAttachment = false

    func bind(_ source: AVPlayerLayer?, pip: PictureInPictureCoordinator) {
        guard self.source !== source else { return }
        backgroundColor = .black
        self.source = source
        self.pip = pip
        pendingAttachment = source != nil
        attachIfReady()
    }

    func unbind() {
        pendingAttachment = false
        if source?.superlayer === layer { source?.removeFromSuperlayer() }
        source = nil
        pip = nil
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        attachIfReady()
    }

    private func attachIfReady() {
        guard pendingAttachment, let source, window != nil, !bounds.isEmpty else { return }
        if let playback = pip?.playback, playback.layer === source, let mini = playback.miniPlayer {
            mini.inlineHostReady(self)
            return
        }
        takeBack(source)
    }

    func takeBack(_ source: AVPlayerLayer) {
        guard self.source === source else { return }
        guard window != nil, !bounds.isEmpty else {
            pendingAttachment = true
            return
        }
        pendingAttachment = false
        if source.superlayer !== layer {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.addSublayer(source)
            source.frame = bounds
            CATransaction.commit()
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        attachIfReady()
        // Both hosts can receive layout passes during a rotation or zoom dismissal.
        // A late layout from the outgoing host must never reclaim or resize the layer.
        guard let source, source.superlayer === layer, window != nil, !bounds.isEmpty else { return }
        if source.frame != bounds {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            source.frame = bounds
            CATransaction.commit()
        }
        if pip?.phase == .restoring {
            Task { @MainActor [weak self] in
                guard let self, self.window != nil, self.source === source, source.superlayer === self.layer else { return }
                self.pip?.surfaceReady(source)
            }
        }
    }
}
