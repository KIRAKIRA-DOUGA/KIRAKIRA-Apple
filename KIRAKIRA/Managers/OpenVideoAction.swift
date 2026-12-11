@MainActor
struct OpenVideoAction: Equatable {
    private struct NoopID: Hashable {}

    static let noop = Self(id: NoopID()) { _ in }

    private let id: AnyHashable
    private let handler: @MainActor (VideoPresentation) -> Void

    init(id: AnyHashable, handler: @escaping @MainActor (VideoPresentation) -> Void) {
        self.id = id
        self.handler = handler
    }

    func callAsFunction(_ presentation: VideoPresentation) {
        handler(presentation)
    }

    func callAsFunction(videoId: Int, transitionSource: AnimationTransitionSource = .none) {
        handler(VideoPresentation(videoId: videoId, transitionSource: transitionSource))
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id
    }
}
