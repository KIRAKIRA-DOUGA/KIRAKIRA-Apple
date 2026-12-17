import AVFoundation
import SwiftUI
import Testing
import UIKit

@testable import KIRAKIRA

@MainActor
struct VideoTransitionTests {
    #if targetEnvironment(macCatalyst)
    @Test(arguments: [false, true])
    func playbackControlsLoadInMacWindow(fullscreen: Bool) throws {
        let controls = VideoPlaybackControls(
            danmakuVisible: .constant(true), model: VideoPlaybackModel(player: AVPlayer()),
            isFullscreen: fullscreen, toggleFullscreen: {}, onClose: {}
        )
        .environment(VideoPullDismissal())
        .environment(PictureInPictureCoordinator(makeController: { _ in nil }))
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = try #require(scene.windows.first { !$0.isHidden })
        let host = UIHostingController(rootView: controls)
        host.view.frame = CGRect(x: 0, y: 0, width: 640, height: 360)
        window.addSubview(host.view)
        defer { host.view.removeFromSuperview() }
        host.view.layoutIfNeeded()
        // Exercise the actual slider that triggered the Mac idiom exception.
        func containsSlider(_ view: UIView) -> Bool {
            view is UISlider || view.subviews.contains(where: containsSlider)
        }
        #expect(containsSlider(host.view))
    }
    #endif

    @Test func onlyTheTappedVisibleInstanceCanBeReused() throws {
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        let list = UIView(frame: CGRect(x: 0, y: 0, width: 400, height: 300))
        list.clipsToBounds = true
        window.addSubview(list)
        let anchor = VideoCardAnchor()
        let first = UIView(frame: CGRect(x: 10, y: 0, width: 180, height: 140))
        let other = UIView(frame: CGRect(x: 210, y: 0, width: 180, height: 140))
        list.addSubview(first)
        list.addSubview(other)
        anchor.view = first
        anchor.videoID = 7
        let source = try #require(VideoCardSource(anchor: anchor, videoID: 7, style: .smallCard))
        // The provider receives a window, not a subview of the list.
        #expect(source.zoomView(in: window) === first)
        first.frame.origin.y = 100
        #expect(source.zoomView(in: window)?.frame.minY == 100)
        first.frame.origin.y = 301
        #expect(source.zoomView(in: window) == nil)
        first.frame.origin.y = 0
        list.isHidden = true
        #expect(source.zoomView(in: window) == nil)
        list.isHidden = false
        #expect(source.zoomView(in: UIWindow(windowScene: scene)) == nil)
        anchor.videoID = 8
        #expect(source.zoomView(in: window) == nil)
        anchor.videoID = 7
        anchor.view = other
        #expect(source.zoomView(in: window) == nil)
    }

    @Test func releasingAnOldSourceDoesNotUnhideANewerOne() throws {
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        let marker = UIView(frame: CGRect(x: 20, y: 100, width: 150, height: 120))
        window.addSubview(marker)
        let anchor = VideoCardAnchor()
        anchor.view = marker
        anchor.videoID = 7
        let old = try #require(VideoCardSource(anchor: anchor, videoID: 7, style: .smallCard))
        let current = try #require(VideoCardSource(anchor: anchor, videoID: 7, style: .smallCard))
        anchor.activeSource = current
        old.releaseCard()
        #expect(anchor.activeSource === current)
        current.releaseCard()
        #expect(anchor.activeSource == nil)
    }

    @Test func aZoomWithoutAVideoTouchCannotDismissThePage() {
        let pull = VideoPullDismissal()
        let page = UIView()
        #expect(!pull.acceptsZoom(velocity: CGVector(dx: 0, dy: 1200), in: page, at: .zero))
        #expect(!pull.isLeaving)
        pull.commitNativeDismissal()
        let committed = pull.phase
        #expect(pull.isLeaving && pull.requestClose() == nil)
        pull.commitNativeDismissal()
        #expect(pull.phase == committed)
    }

    @Test func replacingTheHostInvalidatesAnOutstandingPiPCallback() throws {
        let controller = VideoTransitionController()
        let pip = PictureInPictureCoordinator { _ in nil }
        let old = VideoPullDismissal()
        controller.install(UIViewController(), videoID: 1, source: nil, pull: old, pip: pip)
        let token = try #require(old.requestClose())
        let current = VideoPullDismissal()
        controller.install(UIViewController(), videoID: 2, source: nil, pull: current, pip: pip)
        old.dismiss(token) { Issue.record("The old video closed the new presentation") }
        #expect(old.transition == nil && controller.pull === current)
        #expect(!controller.canUseNativePan && !current.isLeaving)
        #expect(controller.children.count == 1)
    }

    @Test func miniPlayerPanelKeepsVideoAlignedWithCollapsingPage() {
        let panel = MiniPlayerPanel()
        let layer = AVPlayerLayer()
        let pageBounds = CGRect(x: 0, y: 0, width: 400, height: 800)
        let videoRect = CGRect(x: 0, y: 60, width: 400, height: 225)
        let startFrame = CGRect(x: 40, y: 100, width: 320, height: 640) // 0.8x page scale
        panel.mount(layer, size: videoRect.size)
        panel.beginCollapse(
            pageBounds: pageBounds, videoRect: videoRect, hostRect: videoRect,
            snapshot: UIView(frame: pageBounds), startFrame: startFrame, radius: 24
        )
        #expect(panel.isCollapsing)
        let startVideo = panel.visibleVideoFrame()
        #expect(abs(startVideo.minX - 40) < 0.01 && abs(startVideo.minY - 148) < 0.01)
        #expect(abs(startVideo.width - 320) < 0.01 && abs(startVideo.height - 180) < 0.01)

        let target = CGRect(x: 160, y: 600, width: 200, height: 112.5)
        panel.place(target, radius: 28)
        let endVideo = panel.visibleVideoFrame()
        #expect(abs(endVideo.minX - target.minX) < 0.01 && abs(endVideo.minY - target.minY) < 0.01)
        #expect(abs(endVideo.width - target.width) < 0.01 && abs(endVideo.height - target.height) < 0.01)

        panel.finishCollapse()
        #expect(!panel.isCollapsing)
    }

    @Test func miniPlayerPanelKeepsVideoAlignedWhileExpandingToPage() {
        let panel = MiniPlayerPanel()
        let layer = AVPlayerLayer()
        panel.mount(layer, size: CGSize(width: 400, height: 225))
        let startMini = CGRect(x: 160, y: 600, width: 200, height: 112.5)
        panel.place(startMini, radius: 28)

        let pageBounds = CGRect(x: 0, y: 0, width: 1024, height: 768)
        let videoRect = CGRect(x: 0, y: 24, width: 682, height: 383.625)
        panel.beginExpand(
            pageBounds: pageBounds, videoRect: videoRect, hostRect: videoRect,
            snapshot: UIView(frame: pageBounds)
        )
        #expect(panel.isCollapsing)
        let startVideo = panel.visibleVideoFrame()
        #expect(abs(startVideo.minX - startMini.minX) < 0.01 && abs(startVideo.minY - startMini.minY) < 0.01)
        #expect(abs(startVideo.width - startMini.width) < 0.01 && abs(startVideo.height - startMini.height) < 0.01)

        panel.expandToPage(pageBounds)
        let endVideo = panel.visibleVideoFrame()
        #expect(abs(endVideo.minX - videoRect.minX) < 0.01 && abs(endVideo.minY - videoRect.minY) < 0.01)
        #expect(abs(endVideo.width - videoRect.width) < 0.01 && abs(endVideo.height - videoRect.height) < 0.01)
        #expect(panel.frame == pageBounds && panel.layer.cornerRadius == 0)

        panel.finishCollapse()
        #expect(!panel.isCollapsing)
    }
}
