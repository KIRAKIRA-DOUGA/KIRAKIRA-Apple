import SwiftUI
import Testing

@testable import KIRAKIRA

@MainActor
struct VideoDetailPageStateTests {
    @Test(arguments: [VideoDetailTab.info, .comments, .danmakus])
    func changingLayoutDoesNotCommitTheFallback(selection: VideoDetailTab) {
        let pages = VideoDetailPageState()
        pages.select(selection, showsInfoTab: true)
        let rightPane = pages.activeTab(showsInfoTab: false)
        #expect(rightPane == (selection == .info ? .comments : selection))
        pages.select(rightPane, showsInfoTab: false)
        pages.select(.info, showsInfoTab: false)
        #expect(pages.activeTab(showsInfoTab: true) == selection)

        pages.select(.danmakus, showsInfoTab: false)
        #expect(pages.activeTab(showsInfoTab: true) == .danmakus)
        pages.select(.comments, showsInfoTab: false)
        #expect(pages.activeTab(showsInfoTab: true) == .comments)
    }

    @Test func pagesKeepIndependentPositionsDraftAndReactions() {
        let pages = VideoDetailPageState()
        PageScrollState<CGFloat>.Viewport().record(45, in: pages.infoScroll)
        pages.reactions.like.toggle()
        pages.reactions.collection.toggle()
        pages.select(.comments, showsInfoTab: true)
        pages.commentDraft = "Not sent"
        PageScrollState<String>.Viewport().record("comment", in: pages.commentsScroll)
        pages.select(.danmakus, showsInfoTab: true)
        PageScrollState<String>.Viewport().record("danmaku", in: pages.danmakuScroll)
        pages.select(.info, showsInfoTab: true)
        #expect(pages.infoScroll.bookmark == 45)
        #expect(pages.reactions.like.isSelected && pages.reactions.collection.isSelected)
        #expect(!pages.reactions.dislike.isSelected)
        #expect(pages.commentsScroll.bookmark == "comment")
        #expect(pages.danmakuScroll.bookmark == "danmaku")
        #expect(pages.commentDraft == "Not sent")
    }

    @Test func cachedPageDoesNotReapplyItsOwnScrollOffset() {
        let state = PageScrollState<CGFloat>()
        let original = PageScrollState<CGFloat>.Viewport()
        original.record(127.5, in: state)
        #expect(original.restoration(from: state) == nil)
        let rebuilt = PageScrollState<CGFloat>.Viewport()
        #expect(rebuilt.restoration(from: state) == 127.5)
        #expect(rebuilt.restoration(from: state) == nil)
        rebuilt.record(0, in: state)
        #expect(original.restoration(from: state) == 0)
        #expect(original.restoration(from: state) == nil)
    }

    @Test func listRestoresOnlyOnRebuildRefreshOrExternalScroll() {
        let state = PageScrollState<String>()
        let list = PageScrollState<String>.Viewport()
        #expect(list.restoration(from: state, revision: 1) == nil)
        list.record("a", in: state)
        #expect(list.restoration(from: state, revision: 1) == nil)
        #expect(list.restoration(from: state, revision: 2) == "a")
        #expect(list.restoration(from: state, revision: 2) == nil)
        let sheet = PageScrollState<String>.Viewport()
        #expect(sheet.restoration(from: state, revision: 2) == "a")
        sheet.record("b", in: state)
        #expect(list.restoration(from: state, revision: 2) == "b")
        #expect(list.restoration(from: state, revision: 2) == nil)
    }

    @Test(arguments: [true, false])
    func changingPagesDoesNotRefetchLoadedContent(showsInfoTab: Bool) async throws {
        let api = AuthTestAPIService()
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let services = AppServices(apiService: api, credentialStore: AuthTestCredentialStore(), defaults: defaults)
        let session = services.auth.session
        let comments = CommentViewModel()
        let danmaku = DanmakuViewModel()
        let load = Task {
            await comments.fetch(of: 7, apiService: api, session: session)
            await danmaku.fetch(of: 7, apiService: api, session: session)
        }
        await api.waitForRequests(1)
        await api.respond(to: 0, json: #"{"success":true,"videoCommentList":[]}"#)
        await api.waitForRequests(2)
        await api.respond(to: 1, json: #"{"success":true,"danmaku":[]}"#)
        await load.value

        let pages = VideoDetailPageState()
        let tabs = VideoDetailTabs(
            videoId: 7, showsInfoTab: showsInfoTab, addsTopPadding: false,
            commentViewModel: comments, danmakuViewModel: danmaku, pageState: pages, isPresented: true
        ) { _ in EmptyView() }
        let window = UIWindow(windowScene: try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene))
        let host = UIHostingController(rootView: tabs.environment(services))
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true; window.rootViewController = nil }
        let sequence: [VideoDetailTab] = showsInfoTab
            ? [.info, .comments, .danmakus, .info, .comments] : [.comments, .danmakus, .comments]
        for tab in sequence {
            pages.select(tab, showsInfoTab: showsInfoTab)
            host.view.layoutIfNeeded()
            await Task.yield()
            #expect(pages.activeTab(showsInfoTab: showsInfoTab) == tab)
        }
        #expect(comments.state == .empty && danmaku.state == .empty)
        #expect(await api.requestCount == 2)
    }
}
