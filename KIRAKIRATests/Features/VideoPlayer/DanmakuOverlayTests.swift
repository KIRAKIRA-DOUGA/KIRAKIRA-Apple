import AVFoundation
import Testing
import UIKit

@testable import KIRAKIRA

@MainActor
struct DanmakuOverlayTests {
    @Test func overflowKeepsAllLayersInPlaybackOrderEvenAfterRewinding() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        let view = DanmakuRenderView(frame: CGRect(x: 0, y: 0, width: 320, height: 28))
        window.addSubview(view)
        defer { view.removeFromSuperview() }
        let item = AVPlayerItem(asset: AVMutableComposition())
        let style = DanmakuStyle(scale: 1, speed: 1, region: 100, modes: [.top, .rtl])
        let messages = [DanmakuPosition.top, .top, .rtl].enumerated().map { index, mode in
            DanmakuDTO(_id: String(index), text: "Test", color: "FFFFFF", fontSize: .medium, mode: mode,
                       time: Double(index), enableRainbow: nil)
        }
        for time in [4.5, 3.0] {
            view.configure(items: messages, style: style, item: item, position: time, reduceMotion: false)
            view.layoutIfNeeded()
            await view.preparation?.value
        }
        let clock = try #require(view.layer.sublayers?.first?.sublayers?.first as? AVSynchronizedLayer)
        let layers = try #require(clock.sublayers).sorted { $0.zPosition < $1.zPosition }
        try #require(layers.count == 3)
        #expect(layers[0].animation(forKey: "flight")?.beginTime == 2)
        #expect(layers[1].animation(forKey: "flight")?.beginTime == AVCoreAnimationBeginTimeAtZero)
        #expect(layers[2].animation(forKey: "flight")?.beginTime == 1)
    }

    @Test func replacingAPausedBatchDoesNotFreezeAnImplicitTransitionOverNewText() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        let view = DanmakuRenderView(frame: CGRect(x: 0, y: 0, width: 390, height: 220))
        window.addSubview(view)
        defer { view.removeFromSuperview() }
        let item = AVPlayerItem(asset: AVMutableComposition())
        let style = DanmakuStyle(scale: 1, speed: 1, region: 50, modes: [.rtl, .top])
        func configure(_ text: String, opacity: Double = 1) {
            let message = DanmakuDTO(
                _id: "same-id", text: text, color: "FFFFFF", fontSize: .medium, mode: .rtl, time: 2, enableRainbow: nil)
            view.configure(
                items: [message], style: style, item: item, position: 3, reduceMotion: false, opacity: opacity)
            view.layoutIfNeeded()
        }

        configure("Old")
        await view.preparation?.value
        let viewport = try #require(view.layer.sublayers?.first)
        let clock = try #require(viewport.sublayers?.first as? AVSynchronizedLayer)
        #expect(clock.playerItem === item)
        #expect(viewport.bounds.height == 110)
        let oldWidth = try #require(clock.sublayers?.first?.bounds.width)

        configure("Changed while paused")
        await view.preparation?.value
        let sprite = try #require(clock.sublayers?.first)
        #expect(clock.sublayers?.count == 1)
        #expect(clock.animationKeys()?.contains("transition") != true)
        #expect(sprite.bounds.width > oldWidth)
        let animation = try #require(sprite.animation(forKey: "flight") as? CABasicAnimation)
        #expect(animation.keyPath == "position.x" && animation.beginTime == 2 && animation.duration == 6)
        #expect(!animation.isRemovedOnCompletion)

        configure("Changed while paused", opacity: 0.5)
        #expect(view.preparation == nil)
        #expect(viewport.opacity == 0.5)
        #expect(clock.sublayers?.first === sprite)

        configure("Cancelled")
        let pending = try #require(view.preparation)
        view.reset()
        await pending.value
        #expect(pending.isCancelled)
        #expect(clock.sublayers?.isEmpty != false)
        #expect(clock.playerItem == nil)
    }
}
