import Testing
@testable import KIRAKIRA

@Suite
@MainActor
struct VideoCategoryTests {
    @Test
    func allBackendCodesMapToExpectedCategories() {
        let mappings: [(String, VideoCategory)] = [
            ("anime", .anime),
            ("music", .music),
            ("otomad", .otomad),
            ("tech", .tech),
            ("design", .design),
            ("game", .game),
            ("misc", .misc),
        ]
        for (code, category) in mappings {
            #expect(VideoCategory(rawValue: code) == category)
        }
        #expect(VideoCategory(rawValue: "animation") == nil)
        #expect(VideoCategory(rawValue: "other") == nil)
    }
}
