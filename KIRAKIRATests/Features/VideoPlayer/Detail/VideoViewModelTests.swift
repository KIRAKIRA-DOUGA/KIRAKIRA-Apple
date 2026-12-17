import Foundation
import Testing
@testable import KIRAKIRA

@Suite
@MainActor
struct VideoViewModelTests {
    private func load(_ json: String) async -> LoadingState<VideoItem> {
        let api = AuthTestAPIService()
        let session = AuthSession(credentials: BlockingTestSupport.credentials)
        let model = VideoViewModel()
        let request = Task { await model.fetchVideo(of: 7, apiService: api, session: session) }
        await api.waitForRequests(1)
        await api.respond(to: 0, json: json)
        await request.value
        return model.state
    }

    @Test(arguments: [false, true])
    func blockedUploaderWithoutVideoShowsBlockedState(mutual: Bool) async {
        let state = await load("""
            {"success":true,"isBlocked":true,"isBlockedByOther":\(mutual),"isHidden":false}
            """)
        #expect(state == .empty)
    }

    @Test(arguments: [false, true])
    func missingVideoWithoutBlockRemainsAnError(success: Bool) async {
        let state = await load("""
            {"success":\(success),"isBlocked":false,"isBlockedByOther":false,"isHidden":false}
            """)
        #expect(state.errorMessage != nil)
    }

    @Test
    func uploaderBlockingViewerDoesNotSuppressAnAvailableVideo() async {
        let state = await load("""
            {"success":true,"isBlocked":false,"isBlockedByOther":true,"isHidden":true,
             "video":{"videoId":7,"videoPart":[],"title":"Example","description":"Example",
                      "videoCategory":"other","copyright":"original"}}
            """)
        #expect(state.value?.videoId == 7)
    }

    @Test func closingDuringLoadingDiscardsLateVideoMetadata() async {
        let api = AuthTestAPIService()
        let session = AuthSession(credentials: BlockingTestSupport.credentials)
        let model = VideoViewModel()
        let request = Task { await model.fetchVideo(of: 7, apiService: api, session: session) }
        await api.waitForRequests(1)
        request.cancel()
        await api.respond(to: 0, json: """
            {"success":true,"isBlocked":false,"isBlockedByOther":false,"isHidden":false,
             "video":{"videoId":7,"videoPart":[],"title":"Late","description":"Example",
                      "videoCategory":"other","copyright":"original"}}
            """)
        await request.value
        #expect(model.state == .idle)
    }
}
