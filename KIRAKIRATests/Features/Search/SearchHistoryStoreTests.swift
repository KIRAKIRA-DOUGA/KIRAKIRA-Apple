import Foundation
import Testing
@testable import KIRAKIRA

@Suite
@MainActor
final class SearchHistoryStoreTests {
    private let suiteName: String
    private let defaults: UserDefaults
    private let store: SearchHistoryStore

    init() throws {
        let suiteName = "SearchHistoryStoreTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        self.suiteName = suiteName
        self.defaults = defaults
        self.store = SearchHistoryStore(defaults: defaults)
    }

    deinit {
        defaults.removePersistentDomain(forName: suiteName)
    }

    private func entry(_ keyword: String) -> SearchHistoryEntry {
        SearchHistoryEntry(keyword: keyword, tags: [])
    }

    @Test
    func recordTrimsDropsEmptyAndMovesDuplicateToFront() {
        #expect(store.record(entry("   "), owner: "u") == [])
        store.record(entry("first"), owner: "u")
        store.record(entry("second"), owner: "u")
        let entries = store.record(entry("  first  "), owner: "u")
        #expect(entries.map(\.keyword) == ["first", "second"])
        #expect(store.entries(owner: "u").count == 2)
    }

    @Test
    func tagEntriesWithoutPositiveIDsAreDropped() {
        let invalidEntry = SearchHistoryEntry(keyword: nil, tags: [SearchTestSupport.tag(0), SearchTestSupport.tag(-2)])
        #expect(store.record(invalidEntry, owner: "u") == [])
        let valid = store.record(
            SearchHistoryEntry(keyword: nil, tags: [SearchTestSupport.tag(2), SearchTestSupport.tag(0)]),
            owner: "u"
        )
        #expect(valid.map(\.tags.first?.tagId) == [2])
        #expect(valid.first?.tags.count == 1)

        // Duplicate tag IDs within an entry keep only the first occurrence.
        let deduped = store.record(
            SearchHistoryEntry(
                keyword: nil,
                tags: [SearchTestSupport.tag(3, name: "first"), SearchTestSupport.tag(3, name: "dup"), SearchTestSupport.tag(5)]
            ),
            owner: "u"
        )
        #expect(deduped.first?.tags.map(\.tagId) == [3, 5])
        #expect(deduped.first?.id == "tags:3,5")
    }

    @Test
    func keepsThirtyMostRecentEntriesAcrossUpgradesAndNewSearches() throws {
        let history = (0..<40).reversed().map { entry("kw\($0)") }
        defaults.set(try JSONEncoder().encode(history), forKey: "searchHistory.u")
        let recent = Array(history.prefix(30))
        #expect(store.entries(owner: "u") == recent)
        let saved = try #require(defaults.data(forKey: "searchHistory.u"))
        #expect(try JSONDecoder().decode([SearchHistoryEntry].self, from: saved) == recent)

        for i in 40..<50 {
            store.record(entry("kw\(i)"), owner: "u")
        }
        let entries = store.entries(owner: "u")
        #expect(entries.count == 30)
        #expect(entries.first?.keyword == "kw49")
        #expect(entries.last?.keyword == "kw20")
    }

    @Test
    func ownersAreIsolated() {
        store.record(entry("alice"), owner: "a")
        store.record(entry("guest-kw"), owner: "guest")
        #expect(store.entries(owner: "a").map(\.keyword) == ["alice"])
        #expect(store.entries(owner: "guest").map(\.keyword) == ["guest-kw"])
        #expect(store.entries(owner: "b") == [])
    }

    @Test
    func removeAndClear() {
        store.record(entry("a"), owner: "u")
        store.record(entry("b"), owner: "u")
        let remaining = store.remove(id: entry("a").id, owner: "u")
        #expect(remaining.map(\.keyword) == ["b"])
        store.clear(owner: "u")
        #expect(store.entries(owner: "u") == [])
    }

    @Test
    func undecodableDataResetsToEmpty() {
        defaults.set(Data("not json".utf8), forKey: "searchHistory.u")
        #expect(store.entries(owner: "u") == [])
        #expect(defaults.data(forKey: "searchHistory.u") == nil)
    }
}
