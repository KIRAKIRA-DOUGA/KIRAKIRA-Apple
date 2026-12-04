@MainActor
struct PresentLoginAction: Equatable {
    private struct NoopID: Hashable {}

    static let noop = Self(id: NoopID()) {}

    private let id: AnyHashable
    private let handler: @MainActor () -> Void

    init(id: AnyHashable, handler: @escaping @MainActor () -> Void) {
        self.id = id
        self.handler = handler
    }

    func callAsFunction() {
        handler()
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id
    }
}
