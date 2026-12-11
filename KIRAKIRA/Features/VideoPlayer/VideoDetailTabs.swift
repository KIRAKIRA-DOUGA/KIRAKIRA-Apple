import SwiftUI

enum VideoDetailTab: Hashable {
    case info
    case comments
    case danmakus
}

struct VideoDetailTabs<Info: View>: View {
    let videoId: Int
    let showsInfoTab: Bool
    let addsTopPadding: Bool
    let commentViewModel: CommentViewModel
    let danmakuViewModel: DanmakuViewModel
    @Binding var selection: VideoDetailTab
    @ViewBuilder let info: () -> Info

    private var activeTab: VideoDetailTab {
        !showsInfoTab && selection == .info ? .comments : selection
    }

    var body: some View {
        let tabSelection = Binding(
            get: { activeTab },
            set: { selection = $0 }
        )

        VStack {
            switch activeTab {
            case .info:
                info()
            case .comments:
                CommentsView(videoId: videoId, commentViewModel: commentViewModel)
            case .danmakus:
                DanmakuView(videoId: videoId, danmakuViewModel: danmakuViewModel)
                    .padding(.horizontal)
            }
        }
        .safeAreaBar(edge: .top) {
            VStack {
                Picker(.videoTabPicker, selection: tabSelection) {
                    if showsInfoTab {
                        Text(.videoTabInfo).tag(VideoDetailTab.info)
                    }
                    Text(.videoTabComment).tag(VideoDetailTab.comments)
                    Text(.videoTabDanmaku).tag(VideoDetailTab.danmakus)
                }
                .pickerStyle(.segmented)
                .padding(.top, addsTopPadding ? 8 : nil)
                .padding(.horizontal)

                if activeTab == .comments {
                    HStack {
                        Spacer()

                        Button {

                        } label: {
                            Text(verbatim: "1 / 6")
                        }

                        Button {

                        } label: {
                            Label {
                                Text(.videoSortByTime)
                            } icon: {
                                Image(systemName: "arrow.down")
                            }

                        }
                    }
                    .font(.caption)
                    .padding(.horizontal)
                    .buttonStyle(.glass)
                }
            }
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
    }
}
