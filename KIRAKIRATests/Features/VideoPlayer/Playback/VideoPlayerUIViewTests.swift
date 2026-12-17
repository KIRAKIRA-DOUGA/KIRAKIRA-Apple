import AVFoundation
import Testing
import UIKit

@testable import KIRAKIRA

@MainActor
struct VideoPlayerUIViewTests {
    @Test func outgoingHostCannotReclaimLayerDuringRotation() throws {
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        let fullscreen = VideoPlayerUIView(frame: CGRect(x: 0, y: 0, width: 874, height: 402))
        let inline = VideoPlayerUIView(frame: CGRect(x: 0, y: 0, width: 402, height: 226))
        let pip = PictureInPictureCoordinator { _ in nil }
        let source = AVPlayerLayer()
        window.addSubview(fullscreen)
        fullscreen.bind(source, pip: pip)
        fullscreen.layoutIfNeeded()
        #expect(source.superlayer === fullscreen.layer)

        // SwiftUI can mount the destination before dismantling the original host.
        inline.bind(source, pip: pip)
        #expect(source.superlayer === fullscreen.layer)
        window.addSubview(inline)
        inline.layoutIfNeeded()
        #expect(source.superlayer === inline.layer)
        #expect(source.frame == inline.bounds)

        fullscreen.bounds.size = CGSize(width: 402, height: 874)
        fullscreen.setNeedsLayout()
        fullscreen.layoutIfNeeded()
        #expect(source.superlayer === inline.layer)
        #expect(source.frame == inline.bounds)
        fullscreen.unbind()
        #expect(source.superlayer === inline.layer)
        inline.unbind()
        #expect(source.superlayer == nil)
    }
}
