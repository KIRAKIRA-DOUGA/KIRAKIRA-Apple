import SwiftUI
import UIKit

struct VideoCardButton<Label: View>: View {
    @Environment(\.openVideo) private var openVideo
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isInsideVideoPlayer) private var isInsideVideoPlayer
    @State private var anchor = VideoCardAnchor()
    let videoID: Int
    let imageID: String?
    let style: ViewStyle
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button {
            let source = isInsideVideoPlayer || reduceMotion ? nil
                : VideoCardSource(anchor: anchor, videoID: videoID, style: style)
            openVideo(VideoPresentation(videoId: videoID, source: source, posterImageID: imageID))
        } label: {
            label()
                .opacity(anchor.activeSource?.videoID == videoID ? 0 : 1)
                .overlay { Marker(anchor: anchor, videoID: videoID) }
        }
    }

    private struct Marker: UIViewRepresentable {
        let anchor: VideoCardAnchor
        let videoID: Int

        func makeUIView(context: Context) -> UIView {
            let view = UIView()
            view.isUserInteractionEnabled = false
            view.isAccessibilityElement = false
            return view
        }

        func updateUIView(_ view: UIView, context: Context) {
            if anchor.view !== view || anchor.videoID != videoID {
                anchor.activeSource?.releaseCard()
            }
            anchor.view = view
            anchor.videoID = videoID
        }
    }
}

@Observable final class VideoCardAnchor {
    @ObservationIgnored weak var view: UIView?
    @ObservationIgnored var videoID: Int?
    var activeSource: VideoCardSource?
}

/// A second copy of the same video, or a recycled list cell, is not the tapped card.
final class VideoCardSource {
    private weak var anchor: VideoCardAnchor?
    private weak var marker: UIView?
    private weak var window: UIWindow?
    fileprivate let videoID: Int
    private let radius: CGFloat
    private let snapshot: UIView?
    private let initialSize: CGSize
    private let appearance: UIUserInterfaceStyle

    // UIKit animates the actual card marker. Supply its SwiftUI contents once,
    // leaving the underlying button in the layout and accessible throughout.
    func prepareCard() {
        guard let marker, let snapshot, matchesSnapshot(marker.bounds),
              anchor?.view === marker, anchor?.videoID == videoID else { return }
        marker.layer.cornerCurve = .continuous
        marker.layer.cornerRadius = radius
        snapshot.frame = marker.bounds
        snapshot.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        marker.addSubview(snapshot)
        anchor?.activeSource = self
    }

    func releaseCard() {
        snapshot?.removeFromSuperview()
        if anchor?.activeSource === self { anchor?.activeSource = nil }
    }

    init?(anchor: VideoCardAnchor, videoID: Int, style: ViewStyle) {
        guard let marker = anchor.view, let window = marker.window, anchor.videoID == videoID else { return nil }
        self.anchor = anchor
        self.marker = marker
        self.window = window
        self.videoID = videoID
        radius = style.thumbnailCornerRadius
        // Capture only the visible list card, never the player or the presented screen.
        let rect = marker.convert(marker.bounds, to: window)
        initialSize = rect.size
        appearance = marker.traitCollection.userInterfaceStyle
        if !window.isHidden, window.safeAreaLayoutGuide.layoutFrame.contains(rect), !rect.isEmpty {
            snapshot = window.resizableSnapshotView(from: rect, afterScreenUpdates: false, withCapInsets: .zero)
        } else {
            snapshot = nil
        }
    }

    private func matchesSnapshot(_ frame: CGRect) -> Bool {
        guard let snapshot, !snapshot.bounds.isEmpty, marker?.traitCollection.userInterfaceStyle == appearance else { return false }
        return abs(initialSize.width - frame.width) < 1 && abs(initialSize.height - frame.height) < 1
    }

    /// UIKit requests the source again at dismissal. Keep the original instance,
    /// but let UIKit read its current position after a scroll or a rotation.
    func zoomView(in window: UIWindow?) -> UIView? {
        guard let marker, let window, self.window === window, marker.window === window,
            anchor?.view === marker, anchor?.videoID == videoID, !marker.bounds.isEmpty else { return nil }
        var visible = marker.convert(marker.bounds, to: window).intersection(window.bounds)
        var parent = marker.superview
        while let view = parent, view !== window {
            guard !view.isHidden, view.alpha > 0.01 else { return nil }
            if view.clipsToBounds {
                visible = visible.intersection(view.convert(view.bounds, to: window))
            }
            parent = view.superview
        }
        guard !visible.isEmpty else { return nil }
        if !matchesSnapshot(marker.bounds) { releaseCard() }
        return marker
    }
}

extension ViewStyle {
    var thumbnailCornerRadius: CGFloat {
        switch self {
        case .row: 10
        case .smallCard: 12
        case .card: 16
        }
    }
}
