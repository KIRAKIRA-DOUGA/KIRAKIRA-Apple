import Foundation
import Testing
@testable import KIRAKIRA

@Suite
@MainActor
struct TagViewModelTests {
    @Test
    func loadRequestsOnlyThisTag() async {
        let service = MockVideoSearchService()
        var requested: [[Int]] = []
        service.tagHandler = { ids in
            requested.append(ids)
            return [SearchTestSupport.video(1)]
        }
        let model = TagViewModel(tag: SearchTestSupport.tag(7), service: service)

        await model.load()

        #expect(requested == [[7]])
        #expect(service.lookupIDs == [7])
        #expect(model.videos.value?.map(\.videoId) == [1])
    }

    @Test
    func emptyResultShowsEmptyState() async {
        let model = TagViewModel(tag: SearchTestSupport.tag(7), service: MockVideoSearchService())

        await model.load()

        #expect(model.videos == .empty)
    }

    @Test
    func invalidTagSkipsRequest() async {
        let service = MockVideoSearchService()
        let model = TagViewModel(tag: SearchTestSupport.tag(0), service: service)

        await model.load()

        #expect(service.tagCalls == 0)
        #expect(service.lookupIDs.isEmpty)
        #expect(model.videos == .empty)
    }

    @Test
    func failureShowsError() async {
        let service = MockVideoSearchService()
        service.tagHandler = { _ in throw URLError(.notConnectedToInternet) }
        let model = TagViewModel(tag: SearchTestSupport.tag(7), service: service)

        await model.load()

        guard case .error = model.videos else {
            Issue.record("Expected error, got \(model.videos)")
            return
        }
    }

    @Test
    func cancellationRestoresPreviousVideosOrIdle() async {
        let service = MockVideoSearchService()
        service.tagHandler = { _ in throw CancellationError() }
        let model = TagViewModel(tag: SearchTestSupport.tag(7), service: service)

        await model.load()
        #expect(model.videos == .idle)

        let videos = [SearchTestSupport.video(1)]
        service.tagHandler = { _ in videos }
        await model.load()
        service.tagHandler = { _ in throw CancellationError() }
        await model.load()

        #expect(model.videos == .success(videos))
    }

    @Test
    func originalNameUsesOriginalFlag() {
        let tag = VideoTag(tagId: 1, tagNameList: [
            .init(lang: "zhs", tagName: [.init(name: "我的世界", isDefault: true)]),
            .init(lang: "en", tagName: [.init(name: "Minecraft", isOriginalTagName: true)]),
        ])

        #expect(tag.originalName == "Minecraft")
        #expect(SearchTestSupport.tag(2).originalName == nil)
    }

    @Test func nameFailureCanBeRetriedWithoutReloadingVideos() async {
        let service = MockVideoSearchService()
        service.lookupHandler = { _ in throw URLError(.timedOut) }
        service.tagHandler = { _ in [SearchTestSupport.video(1)] }
        let model = TagViewModel(tag: SearchTestSupport.tag(7), service: service)
        await model.load()
        #expect(model.tag.errorMessage != nil)
        #expect(model.videos.value?.count == 1)
        let fresh = SearchTestSupport.tag(7, name: "Updated")
        service.lookupHandler = { _ in fresh }
        await model.loadTag()
        #expect(model.tag.value == fresh)
        #expect(service.tagCalls == 1 && service.lookupIDs == [7, 7])
        service.tagHandler = { _ in throw URLError(.timedOut) }
        await model.loadVideos()
        #expect(model.videoRefreshError != nil && model.videos.value?.count == 1)
        #expect(service.lookupIDs.count == 2)
    }

    @Test func failedRefreshAndCancellationKeepLoadedNames() async {
        let service = MockVideoSearchService()
        let tag = SearchTestSupport.tag(7)
        service.lookupHandler = { _ in tag }
        let model = TagViewModel(tag: tag, service: service)
        await model.loadTag()
        service.lookupHandler = { _ in throw URLError(.timedOut) }
        await model.loadTag()
        #expect(model.tag.value == tag && model.tagRefreshError != nil)
        service.lookupHandler = { _ in throw CancellationError() }
        await model.loadTag()
        #expect(model.tag.value == tag && model.tagRefreshError == nil)
    }

    @Test func staleSessionCannotPublishDelayedNames() async {
        let session = AuthSession()
        let service = MockVideoSearchService()
        let gate = AsyncGate<VideoTag?>()
        service.lookupHandler = { _ in try await gate.value() }
        let model = TagViewModel(tag: VideoTag(tagId: 7), service: service, session: session)
        let task = Task { await model.loadTag() }
        await gate.waitUntilStarted()
        session.activate(PrivacyTestSupport.credentials())
        gate.resume(.success(SearchTestSupport.tag(7)))
        await task.value
        #expect(model.tag.value == nil)
    }
}
