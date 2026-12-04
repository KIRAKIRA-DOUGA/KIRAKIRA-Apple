import SwiftUI

struct VideoDetailPrimaryPane<Player: View, Info: View>: View {
    @Environment(\.splitArrangementAxis) private var splitAxis
    let horizontalMaxPlayerHeight: CGFloat?
    let extendsBackgroundIntoSafeArea: Bool
    let ignoresTopSafeArea: Bool
    @ViewBuilder let player: () -> Player
    @ViewBuilder let info: () -> Info

    private var playerBackgroundSafeAreaEdges: Edge.Set {
        guard extendsBackgroundIntoSafeArea else { return [] }
        return splitAxis == .horizontal ? [.top, .leading] : [.top, .horizontal]
    }

    var body: some View {
        VStack(spacing: 0) {
            playerContainer
            if splitAxis == .horizontal {
                info()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private var playerContainer: some View {
        if splitAxis == .horizontal {
            styledPlayer(
                Color.clear
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .frame(maxHeight: horizontalMaxPlayerHeight)
                    .overlay { player() }
            )
        } else {
            styledPlayer(
                player()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            )
        }
    }

    private func styledPlayer<Content: View>(_ content: Content) -> some View {
        content
            .background(.black, ignoresSafeAreaEdges: playerBackgroundSafeAreaEdges)
            .ignoresSafeArea(edges: ignoresTopSafeArea ? .top : [])
            .layoutPriority(1)
    }
}
