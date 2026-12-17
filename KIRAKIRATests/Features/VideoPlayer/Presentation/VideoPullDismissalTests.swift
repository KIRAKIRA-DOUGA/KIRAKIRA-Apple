import CoreGraphics
import Testing
import UIKit

@testable import KIRAKIRA

@MainActor
struct VideoPullDismissalTests {
    @Test func edgeBackCommitsOnceAndDoesNotBecomeADownwardPull() throws {
        let pull = VideoPullDismissal()
        pull.beginEdge(width: 402)
        pull.moveEdge(134)
        #expect(!pull.end(translation: 200, velocity: 1200))
        #expect(pull.endEdge(translation: 134, velocity: 0))
        #expect(pull.fromEdge && pull.distance == 0)
        #expect(!pull.endEdge(translation: 220, velocity: 1000))
        let token = try #require(pull.requestClose())
        #expect(pull.requestClose() == nil)
        pull.reset()
        pull.dismiss(token) { Issue.record("A stale gesture dismissed the next video") }
        #expect(!pull.fromEdge && pull.phase == .idle)
    }

    @Test func edgeBackCanReverseOrCancelAndRetry() {
        let pull = VideoPullDismissal()
        pull.beginEdge(width: 402)
        #expect(!pull.endEdge(translation: 100, velocity: 0))
        pull.beginEdge(width: 402)
        pull.moveEdge(210)
        #expect(!pull.endEdge(translation: 160, velocity: 0))
        pull.beginEdge(width: 402)
        pull.cancel()
        #expect(!pull.endEdge(translation: 200, velocity: 1100))
        pull.beginEdge(width: 402)
        #expect(pull.endEdge(translation: 40, velocity: 1100))
    }

    @Test func rightToLeftEdgeBackTracksNegativeOffsetAndRespectsLayoutDirection() throws {
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        let view = UIView(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        view.semanticContentAttribute = .forceRightToLeft
        window.addSubview(view)

        let controller = VideoTransitionController()
        let pip = PictureInPictureCoordinator { _ in nil }
        let pull = VideoPullDismissal()
        let cardSourceView = UIView(frame: CGRect(x: 16, y: 120, width: 160, height: 90))
        window.addSubview(cardSourceView)
        let anchor = VideoCardAnchor()
        anchor.view = cardSourceView
        anchor.videoID = 42
        let source = try #require(VideoCardSource(anchor: anchor, videoID: 42, style: .smallCard))
        controller.install(UIViewController(), videoID: 42, source: source, pull: pull, pip: pip)
        window.addSubview(controller.view)
        controller.view.frame = window.bounds

        let pan = UIPanGestureRecognizer()
        view.addGestureRecognizer(pan)
        pull.zoomEdge = pan
        #expect(!pull.acceptsZoom(velocity: CGVector(dx: 1200, dy: 0), in: view, at: .zero))
        #expect(pull.acceptsZoom(velocity: CGVector(dx: -1200, dy: 0), in: view, at: .zero))

        pull.beginEdge(width: 402, rightToLeft: true)
        #expect(pull.edgeRightToLeft)
        pull.moveEdge(160)
        #expect(pull.endEdge(translation: 160, velocity: 500))
        #expect(pull.phase == .committed)
        pull.reset()
        #expect(!pull.edgeRightToLeft)
    }

    @Test func onlyPredominantlyDownwardPansBegin() {
        #expect(!VideoPullDismissal.isDownward(.zero))
        #expect(!VideoPullDismissal.isDownward(CGPoint(x: 0, y: -20)))
        #expect(!VideoPullDismissal.isDownward(CGPoint(x: 16, y: 20)))
        #expect(!VideoPullDismissal.isDownward(CGPoint(x: -16, y: 19)))
        #expect(VideoPullDismissal.isDownward(CGPoint(x: -16, y: 21)))
    }

    @Test func backDirectionFallsBackToTranslationAndRelaxesScreenEdgeAngle() {
        // Low velocity falls back to translation.
        #expect(VideoPullDismissal.isBackDirection(
            velocity: .zero, translation: CGPoint(x: 8, y: 2), isRightToLeft: false, fromScreenEdge: false
        ))
        #expect(!VideoPullDismissal.isBackDirection(
            velocity: CGPoint(x: 4, y: 3), translation: CGPoint(x: -12, y: 0), isRightToLeft: false, fromScreenEdge: false
        ))

        // Screen edge accepts moderate diagonal swipes, while content pans require back > abs(y).
        #expect(VideoPullDismissal.isBackDirection(
            velocity: CGPoint(x: 100, y: 140), translation: .zero, isRightToLeft: false, fromScreenEdge: true
        ))
        #expect(!VideoPullDismissal.isBackDirection(
            velocity: CGPoint(x: 100, y: 140), translation: .zero, isRightToLeft: false, fromScreenEdge: false
        ))
        #expect(!VideoPullDismissal.isBackDirection(
            velocity: CGPoint(x: 40, y: 140), translation: .zero, isRightToLeft: false, fromScreenEdge: true
        ))

        // RTL reverses horizontal expectation.
        #expect(VideoPullDismissal.isBackDirection(
            velocity: CGPoint(x: -100, y: 140), translation: .zero, isRightToLeft: true, fromScreenEdge: true
        ))
        #expect(!VideoPullDismissal.isBackDirection(
            velocity: CGPoint(x: 100, y: 0), translation: .zero, isRightToLeft: true, fromScreenEdge: true
        ))
    }

    @Test(arguments: [(400.0, 100.0), (800.0, 144.0), (1200.0, 160.0)])
    func distanceThreshold(height: Double, threshold: Double) {
        let pull = VideoPullDismissal()
        pull.begin(height: height)
        pull.move(10)
        #expect(pull.distance == 0)
        #expect(!pull.end(translation: threshold - 1, velocity: 0))
        #expect(pull.phase == .idle && pull.distance == 0)
        pull.begin(height: height)
        #expect(pull.end(translation: threshold, velocity: 0))
        #expect(pull.phase == .committed)
        #expect(!pull.end(translation: threshold, velocity: 1000))
    }

    @Test func flickNeedsBothSpeedAndTravel() {
        let pull = VideoPullDismissal()
        pull.begin(height: 800)
        #expect(!pull.end(translation: 23, velocity: 1200))
        pull.begin(height: 800)
        #expect(!pull.end(translation: 30, velocity: 900))
        pull.begin(height: 800)
        #expect(pull.end(translation: 24, velocity: 901))
    }

    @Test func dismissIgnoresDuplicateAndInvalidatedCompletions() throws {
        let pull = VideoPullDismissal()
        var dismissals = 0
        pull.begin(height: 874)
        #expect(pull.end(translation: 215, velocity: 0))
        let token = try #require(pull.requestClose())
        #expect(pull.requestClose() == nil)
        pull.dismiss(token) { dismissals += 1 }
        pull.dismiss(token) { dismissals += 1 }
        #expect(dismissals == 1 && pull.isLeaving)

        pull.reset()
        pull.begin(height: 874)
        #expect(pull.end(translation: 215, velocity: 0))
        let stale = try #require(pull.requestClose())
        pull.reset() // The account changed while waiting for PiP.
        #expect(!pull.isLeaving && pull.distance == 0)
        let buttonClose = try #require(pull.requestClose())
        pull.dismiss(stale) { dismissals += 1 }
        #expect(dismissals == 1 && pull.isLeaving)
        pull.dismiss(buttonClose) { dismissals += 1 }
        #expect(dismissals == 2)
    }

    @Test func reversingAndInterruptionCancelEvenPastThreshold() {
        let pull = VideoPullDismissal()
        pull.begin(height: 800)
        pull.move(240)
        #expect(pull.progress == 1)
        #expect(!pull.end(translation: 200, velocity: 0))
        pull.begin(height: 800)
        #expect(!pull.end(translation: 200, velocity: -500))
        pull.begin(height: 800)
        pull.move(240)
        pull.cancel()
        pull.move(250)
        #expect(!pull.end(translation: 260, velocity: 1200))
        #expect(pull.phase == .idle && pull.progress == 0)
    }
}
