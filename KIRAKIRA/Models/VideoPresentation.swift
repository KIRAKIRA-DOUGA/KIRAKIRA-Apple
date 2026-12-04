struct VideoPresentation: Identifiable, Hashable {
    let videoId: Int
    let transitionSource: AnimationTransitionSource

    var id: Int { videoId }

    init(videoId: Int, transitionSource: AnimationTransitionSource = .none) {
        self.videoId = videoId
        self.transitionSource = transitionSource
    }
}
