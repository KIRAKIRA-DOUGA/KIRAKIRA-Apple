import AVFoundation

@testable import KIRAKIRA

@MainActor
final class MockPictureInPictureController: PictureInPictureControlling {
    var possible = true
    var automatic = false
    var onEvent: ((PictureInPictureEvent) -> Void)?
    private(set) var stops = 0

    func stop() { stops += 1 }
    func send(_ event: PictureInPictureEvent) { onEvent?(event) }
}

nonisolated final class MockPictureInPicturePlayer: AVPlayer, @unchecked Sendable {
    private var item: AVPlayerItem?
    var playbackStatus: AVPlayer.TimeControlStatus
    private(set) var plays = 0
    private(set) var pauses = 0
    private(set) var addedObservers = 0
    private(set) var removedObservers = 0

    @MainActor
    init(status: AVPlayer.TimeControlStatus = .playing) {
        playbackStatus = status
        super.init()
        item = AVPlayerItem(asset: AVMutableComposition())
    }

    override var currentItem: AVPlayerItem? { item }
    override func replaceCurrentItem(with item: AVPlayerItem?) { self.item = item }
    override var timeControlStatus: AVPlayer.TimeControlStatus { playbackStatus }

    override func play() {
        plays += 1
        playbackStatus = .playing
    }

    override func pause() {
        pauses += 1
        playbackStatus = .paused
    }

    override func addPeriodicTimeObserver(
        forInterval interval: CMTime, queue: DispatchQueue?, using block: @escaping @Sendable (CMTime) -> Void
    ) -> Any {
        addedObservers += 1
        return super.addPeriodicTimeObserver(forInterval: interval, queue: queue, using: block)
    }

    override func removeTimeObserver(_ observer: Any) {
        removedObservers += 1
        super.removeTimeObserver(observer)
    }
}
