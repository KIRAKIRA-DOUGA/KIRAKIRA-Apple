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
}
