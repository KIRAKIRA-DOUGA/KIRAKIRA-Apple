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
            playerSize
                .overlay { player() }
                .background(.black, ignoresSafeAreaEdges: playerBackgroundSafeAreaEdges)
                .ignoresSafeArea(edges: ignoresTopSafeArea ? .top : [])
                .layoutPriority(1)
            if splitAxis == .horizontal {
                info()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private var playerSize: some View {
        if splitAxis == .horizontal {
            Color.clear
                .aspectRatio(16 / 9, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .frame(maxHeight: horizontalMaxPlayerHeight)
        } else {
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
