import CoreGraphics
import Observation

enum VideoDetailTab: Hashable {
    case info, comments, danmakus
}

/// Owned by the playback, not by the pages SwiftUI chooses to keep mounted.
@MainActor @Observable
final class VideoDetailPageState {
    private(set) var selection: VideoDetailTab = .info
    var commentDraft = ""
    var reactions = VideoDetailActions.Reactions()
    let infoScroll = PageScrollState<CGFloat>()
    let commentsScroll = PageScrollState<String>()
    let danmakuScroll = PageScrollState<String>()

    func activeTab(showsInfoTab: Bool) -> VideoDetailTab {
        !showsInfoTab && selection == .info ? .comments : selection
    }

    func select(_ tab: VideoDetailTab, showsInfoTab: Bool) {
        // The split layout's default right pane isn't a new user selection.
        guard showsInfoTab || tab != .info, tab != activeTab(showsInfoTab: showsInfoTab) else { return }
        selection = tab
    }
}
