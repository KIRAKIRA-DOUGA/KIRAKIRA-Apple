import SwiftUI

struct VideoDetailLayout<Player: View, Info: View, Tabs: View>: View {
    let usesBlackStatusBar: Bool
    let ignoresTopSafeAreaForPlayer: Bool
    @ViewBuilder let player: () -> Player
    @ViewBuilder let info: () -> Info
    @ViewBuilder let tabs: (_ showsInfoTab: Bool) -> Tabs

    var body: some View {
        GeometryReader { geometry in
            let idealHorizontalRatio: CGFloat = geometry.size.width >= 1000 ? 2 / 3 : 3 / 5
            let verticalPlayerHeight = min(geometry.size.width * 9 / 16, geometry.size.height * 0.42)
            let horizontalMaxPlayerHeight = geometry.size.height > 0 ? geometry.size.height * 0.65 : nil

            ArrangementView {
                VideoDetailPrimaryPane(
                    horizontalMaxPlayerHeight: horizontalMaxPlayerHeight,
                    extendsBackgroundIntoSafeArea: usesBlackStatusBar,
                    ignoresTopSafeArea: ignoresTopSafeAreaForPlayer
                ) {
                    player()
                } info: {
                    info()
                }
                .layoutPriority(1)
                .splitArrangementLayoutRatio(minHorizontal: 0.5, idealHorizontal: idealHorizontalRatio)
                .splitArrangementLayoutSize(minWidth: 320, idealHeight: verticalPlayerHeight)
            } secondary: {
                VideoDetailSecondaryPane { showsInfoTab in
                    tabs(showsInfoTab)
                }
            }
            .arrangementViewStyle(.split)
        }
    }

    private struct VideoDetailSecondaryPane<Content: View>: View {
        @Environment(\.splitArrangementAxis) private var splitAxis
        @ViewBuilder let content: (_ showsInfoTab: Bool) -> Content

        var body: some View {
            content(splitAxis != .horizontal)
        }
    }
}
