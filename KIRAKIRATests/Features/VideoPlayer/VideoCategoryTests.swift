import Foundation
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
        #expect(VideoCategory.allCases.map(\.rawValue) == mappings.map(\.0))
    }

    @Test
    func unknownCodesAreNotNormalizedOrMappedToOther() {
        for code in ["animation", "other", "hot", "latest", "future_category", "ANIME", "Music", " music", "music ", "", " \n\t", "**misc**"] {
            #expect(VideoCategory(rawValue: code) == nil, "\(code)")
        }
    }

    @Test
    func simplifiedChineseNames() {
        let expected: [(VideoCategory, String)] = [
            (.anime, "动画"),
            (.music, "音乐"),
            (.otomad, "音MAD"),
            (.tech, "科技"),
            (.design, "设计"),
            (.game, "游戏"),
            (.misc, "综合"),
        ]
        for (category, name) in expected {
            #expect(resolve(category.title, locale: "zh-Hans") == name, "\(category.rawValue)")
        }
    }

    @Test
    func englishNamesReuseExistingAppleTerminology() {
        let expected: [(VideoCategory, String)] = [
            (.anime, "Animation"),
            (.music, "Music"),
            (.otomad, "OtoMAD"),
            (.tech, "Technology"),
            (.design, "Design"),
            (.game, "Game"),
            (.misc, "Misc"),
        ]
        for (category, name) in expected {
            #expect(resolve(category.title, locale: "en") == name, "\(category.rawValue)")
        }
    }

    @Test
    func localeCanChangeWithoutChangingCategory() {
        let title = VideoCategory.misc.title
        #expect(resolve(title, locale: "en") == "Misc")
        #expect(resolve(title, locale: "zh-Hans") == "综合")
        #expect(resolve(title, locale: "en") == "Misc")
    }

    @Test
    func browseCategoryIdentityAndOtherTerminologyRemainUnchanged() {
        #expect(Category.allCases.map(\.rawValue) == [
            "hot", "latest", "animation", "music", "otomad", "tech", "design", "game", "other",
        ])
        #expect(Category.animation.id == "animation")
        #expect(Category.other.id == "other")
        #expect(resolve(.categoryOther, locale: "zh-Hans") == "其他")
        #expect(resolve(.categoryOther, locale: "en") == "Other")
    }

    private func resolve(_ resource: LocalizedStringResource, locale: String) -> String {
        var resource = resource
        resource.locale = Locale(identifier: locale)
        return String(localized: resource)
    }
}
