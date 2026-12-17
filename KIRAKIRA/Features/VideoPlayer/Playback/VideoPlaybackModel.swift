import AVFoundation
import Observation

@MainActor
@Observable
final class VideoPlaybackModel {
    let player: AVPlayer
    private(set) var duration: Double?
    private(set) var elapsed: Double = 0
    private var playbackIsPlaying = false
    private(set) var isAdvancing = false
    private(set) var hasEnded = false
    private(set) var canPlay: Bool
    private(set) var canSeek = false
    private var scrubbing = false
    private(set) var controlsVisible = true
    var voiceOverEnabled = false {
        didSet { showControls() }
    }

    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    @ObservationIgnored private var hideTask: Task<Void, Never>?
    @ObservationIgnored private var didPreload = false
    @ObservationIgnored private var seekID: UUID?
    @ObservationIgnored private var pendingSeek: Double?

    var isPlaying: Bool {
        get { playbackIsPlaying }
        set {
            if newValue {
                if let duration, hasEnded || elapsed >= duration { progress = 0 }
                hasEnded = false
                player.play()
            } else {
                player.pause()
            }
            playbackIsPlaying = newValue
            showControls()
        }
    }

    var isScrubbing: Bool {
        get { scrubbing }
        set {
            guard scrubbing != newValue else { return }
            scrubbing = newValue
            showControls()
        }
    }

    var progress: Double {
        get {
            guard let duration else { return 0 }
            return min(max(elapsed / duration, 0), 1)
        }
        set {
            guard canSeek, let duration, newValue.isFinite else { return }
            elapsed = min(max(newValue, 0), 1) * duration
            hasEnded = elapsed >= duration
            pendingSeek = elapsed
            seekToPendingPosition()
            showControls()
        }
    }

    var elapsedText: String { formattedTime(elapsed) }
    var remainingText: String { duration.map { "−\(formattedTime(max(0, $0 - elapsed)))" } ?? "--:--" }

    init(player: AVPlayer) {
        self.player = player
        canPlay = Self.hasPlayableItem(player)
    }

    private static func hasPlayableItem(_ player: AVPlayer) -> Bool {
        guard let item = player.currentItem else { return false }
        return item.status != .failed && player.status != .failed
    }

    func markEnded() {
        hasEnded = true
    }

    isolated deinit {
        hideTask?.cancel()
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
            player.cancelPendingPrerolls()
        }
    }

    func start() {
        guard timeObserver == nil else {
            showControls()
            return
        }
        observations = [
            player.observe(\.status, options: [.initial, .new]) { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    self?.preloadIfReady()
                    self?.refresh()
                }
            },
            player.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] _, _ in
                Task { @MainActor [weak self] in self?.refresh() }
            },
        ]
        if let item = player.currentItem {
            observations += [
                item.observe(\.duration, options: [.initial, .new]) { [weak self] _, _ in
                    Task { @MainActor [weak self] in self?.refresh() }
                },
                item.observe(\.status, options: [.initial, .new]) { [weak self] _, _ in
                    Task { @MainActor [weak self] in self?.refresh() }
                },
            ]
        }
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
        showControls()
    }

    func stop() {
        hideTask?.cancel()
        hideTask = nil
        observations.removeAll()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        player.cancelPendingPrerolls()
        scrubbing = false
        playbackIsPlaying = false
        isAdvancing = false
        hasEnded = false
        canPlay = false
        canSeek = false
        if seekID != nil { player.currentItem?.cancelPendingSeeks() }
        seekID = nil
        pendingSeek = nil
        didPreload = false
    }

    // Coalesce drag updates while AVPlayer completes the current seek. Observer
    // updates must not overwrite the user's position until the latest seek finishes.
    private func seekToPendingPosition() {
        guard seekID == nil, let position = pendingSeek else { return }
        pendingSeek = nil
        let id = UUID()
        seekID = id
        player.seek(to: CMTime(seconds: position, preferredTimescale: 600)) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.seekID == id else { return }
                self.seekID = nil
                if self.pendingSeek != nil {
                    self.seekToPendingPosition()
                } else {
                    self.refresh()
                }
            }
        }
    }

    func skip(by seconds: Double) {
        guard canSeek, let duration, duration > 0 else { return }
        let target = min(max(elapsed + seconds, 0), duration)
        progress = target / duration
    }

    func toggleControls() {
        if controlsVisible && !voiceOverEnabled {
            hideControls()
        } else {
            showControls()
        }
    }

    func hideControls() {
        hideTask?.cancel()
        hideTask = nil
        controlsVisible = false
    }

    func showControls() {
        hideTask?.cancel()
        hideTask = nil
        controlsVisible = true
        scheduleHide()
    }

    private func preloadIfReady() {
        guard timeObserver != nil, !didPreload, player.status == .readyToPlay else { return }
        didPreload = true
        if player.timeControlStatus == .paused { player.preroll(atRate: 1, completionHandler: nil) }
    }

    private func refresh() {
        guard timeObserver != nil else { return }
        let wasAdvancing = isAdvancing
        let seconds = player.currentItem?.duration.seconds ?? .nan
        duration = seconds.isFinite && seconds > 0 ? seconds : nil
        canPlay = Self.hasPlayableItem(player)
        canSeek = duration != nil && player.currentItem?.status == .readyToPlay
        playbackIsPlaying = player.timeControlStatus != .paused
        isAdvancing = player.timeControlStatus == .playing
        if !isScrubbing && seekID == nil && pendingSeek == nil {
            let position = player.currentTime().seconds
            elapsed = position.isFinite ? max(0, position) : 0
            if hasEnded, isAdvancing, let duration, elapsed < duration { hasEnded = false }
        }
        if (wasAdvancing && !isAdvancing) || voiceOverEnabled {
            showControls()
        } else {
            scheduleHide()
        }
    }

    private func scheduleHide() {
        guard hideTask == nil, controlsVisible, isAdvancing, !isScrubbing, !voiceOverEnabled else { return }
        hideTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            guard let self else { return }
            self.hideTask = nil
            self.controlsVisible = false
        }
    }

    private func formattedTime(_ seconds: Double) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}
