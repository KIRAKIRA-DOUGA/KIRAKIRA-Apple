import Foundation
import Testing
@testable import KIRAKIRA

@Suite
struct VideoSearchModelTests {
    @Test
    func relevanceKeepsInputOrder() {
        let videos = [
            SearchTestSupport.video(3, watchedCount: 1),
            SearchTestSupport.video(1, watchedCount: 9),
        ]
        #expect(sortedSearchVideos(videos, sort: .relevance, order: .ascending).map(\.videoId) == [3, 1])
        #expect(sortedSearchVideos(videos, sort: .relevance, order: .descending).map(\.videoId) == [3, 1])
    }

    @Test
    func sortingIsStableAndMissingValuesAlwaysLast() {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let videos = [
            SearchTestSupport.video(1, watchedCount: nil, duration: 10, uploadDate: nil),
            SearchTestSupport.video(2, watchedCount: 5, duration: nil, uploadDate: date),
            SearchTestSupport.video(3, watchedCount: 5, duration: 20, uploadDate: date.addingTimeInterval(100)),
            SearchTestSupport.video(4, watchedCount: 8, duration: 20, uploadDate: nil),
        ]
        #expect(
            sortedSearchVideos(videos, sort: .views, order: .descending).map(\.videoId) == [4, 2, 3, 1]
        )
        #expect(
            sortedSearchVideos(videos, sort: .views, order: .ascending).map(\.videoId) == [2, 3, 4, 1]
        )
        #expect(
            sortedSearchVideos(videos, sort: .duration, order: .ascending).map(\.videoId) == [1, 3, 4, 2]
        )
        #expect(
            sortedSearchVideos(videos, sort: .uploadDate, order: .descending).map(\.videoId) == [3, 2, 1, 4]
        )
    }

    @Test
    func historyEntryIDs() {
        let keyword = SearchHistoryEntry(keyword: "abc", tags: [])
        #expect(keyword.id == "keyword:abc")
        let tags = SearchHistoryEntry(keyword: nil, tags: [SearchTestSupport.tag(3), SearchTestSupport.tag(1)])
        #expect(tags.id == "tags:1,3")
    }
}
