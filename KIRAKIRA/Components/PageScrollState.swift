import SwiftUI

/// The playback keeps a bookmark, not a live binding to the visible scroll view.
@MainActor
final class PageScrollState<Position: Equatable> {
    private(set) var bookmark: Position?

    /// One per mounted scroll container. A cached container already has its exact
    /// native offset, even if only part of the first row is visible.
    final class Viewport {
        private var local: Position?
        private var revision = 0
        var scrolling = false

        func record(_ position: Position, in state: PageScrollState) {
            local = position
            state.bookmark = position
        }

        func restoration(from state: PageScrollState, revision: Int = 0) -> Position? {
            guard !scrolling, local != state.bookmark || self.revision != revision else { return nil }
            local = state.bookmark
            self.revision = revision
            return local
        }
    }
}

/// The introduction is continuous text, so it has no row to anchor to.
struct PageScrollRestoration: ViewModifier {
    let state: PageScrollState<CGFloat>
    let isActive: Bool
    @State private var viewport = PageScrollState<CGFloat>.Viewport()
    @State private var position = ScrollPosition()

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                max(0, geometry.contentOffset.y + geometry.contentInsets.top)
            } action: { _, offset in
                if isActive && viewport.scrolling { viewport.record(offset, in: state) }
            }
            .onScrollPhaseChange { _, phase, context in
                if isActive && viewport.scrolling && phase == .idle {
                    let geometry = context.geometry
                    viewport.record(max(0, geometry.contentOffset.y + geometry.contentInsets.top), in: state)
                }
                viewport.scrolling = phase.isScrolling && phase != .tracking
            }
            .onDisappear { viewport.scrolling = false }
            .onChange(of: isActive, initial: true) {
                guard isActive, let offset = viewport.restoration(from: state) else { return }
                position.scrollTo(y: offset)
            }
    }
}

/// List owns cell reuse, separators and exact scrolling. ScrollViewReader is only
/// needed to find the original item after rebuilding the page or replacing its data.
struct PageList<Item: Identifiable, Header: View, Row: View>: View where Item.ID == String {
    let items: [Item]
    let state: PageScrollState<String>
    let revision: Int
    let isActive: Bool
    @ViewBuilder let header: () -> Header
    @ViewBuilder let row: (Item) -> Row
    @Namespace private var listSpace
    @State private var topInset: CGFloat = 0
    @State private var viewport = PageScrollState<String>.Viewport()

    var body: some View {
        ScrollViewReader { proxy in
            List {
                Section {
                    header()
                    ForEach(items) { item in
                        row(item)
                            .onGeometryChange(for: Bool.self) { [listSpace, topInset] geometry in
                                let frame = geometry.frame(in: .named(listSpace))
                                return frame.minY <= topInset && frame.maxY > topInset
                            } action: { atTop in
                                if atTop && isActive && viewport.scrolling {
                                    viewport.record(item.id, in: state)
                                }
                            }
                            .listRowInsets(.vertical, 0)
                    }
                }
                .listSectionSeparator(.hidden)
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 0)
            .coordinateSpace(name: listSpace)
            .scrollBounceBehavior(.always, axes: .vertical)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentInsets.top } action: { _, inset in
                topInset = inset
            }
            .onScrollPhaseChange { _, phase in
                viewport.scrolling = phase.isScrolling && phase != .tracking
            }
            .onDisappear { viewport.scrolling = false }
            .onChange(of: isActive, initial: true) { restore(using: proxy) }
            .onChange(of: revision) { restore(using: proxy) }
        }
    }

    private func restore(using proxy: ScrollViewProxy) {
        guard isActive, !items.isEmpty, let id = viewport.restoration(from: state, revision: revision),
            items.contains(where: { $0.id == id }) else { return }
        proxy.scrollTo(id, anchor: .top)
    }
}
