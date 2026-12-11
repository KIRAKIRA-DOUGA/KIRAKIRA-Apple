@MainActor
struct SelectTabAction: Equatable {
    private struct NoopID: Hashable {}

    static let noop = Self(id: NoopID()) { _ in }

    private let id: AnyHashable
    private let handler: @MainActor (MainTab) -> Void

    init(id: AnyHashable, handler: @escaping @MainActor (MainTab) -> Void) {
        self.id = id
        self.handler = handler
    }

    func callAsFunction(_ tab: MainTab) {
        handler(tab)
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id
    }
}
