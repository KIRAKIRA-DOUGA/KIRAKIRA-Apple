import Foundation
import Testing
@testable import KIRAKIRA

@Suite
@MainActor
struct BlockingSettingsModelTests {
    @Test
    func everyCategoryUsesExpectedWireField() throws {
        let fields = ["blockUid", "hideUid", "tagId", "blockKeyword", "blockRegex"]
        for (category, field) in zip(BlockingRuleCategory.allCases, fields) {
            let numeric = category.isUser || category == .tag
            let data = try JSONEncoder().encode(BlockingChangeRequestDTO(category: category, target: numeric ? "42" : " rule "))
            let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect(object.count == 1)
            if numeric { #expect(object[field] as? Int == 42) }
            else { #expect(object[field] as? String == " rule ") }
        }
    }

    @Test
    func missingUserUIDDoesNotTreatUUIDAsRemovableUID() {
        let rule = BlockingRule(category: .block, value: "42", createdAt: .distantPast)
        #expect(rule.target == nil)
        #expect(rule.id == "block:42")
        #expect(rule.displayName == "42")
        #expect(BlockingRule(category: .hide, value: "uuid", createdAt: .distantPast, uid: 42).target == "42")
        #expect(BlockingRule(category: .tag, value: "42", createdAt: .distantPast).target == "42")
        #expect(BlockingRule(category: .tag, value: "-1", createdAt: .distantPast).target == nil)
        #expect(BlockingRule(category: .keyword, value: " exact ", createdAt: .distantPast).target == " exact ")
    }

    @Test
    func listValidatesAllCategoriesAndMillisecondsAndDeduplicates() throws {
        for category in BlockingRuleCategory.allCases {
            let entry = BlockingTestSupport.entry(category)
            let page = try BlockingTestSupport.list([entry, entry], count: 1).validated(category: category, page: 0)
            #expect(page.entries.count == 1)
            #expect(page.total == 1)
            #expect(page.page == 0)
            #expect(page.entries[0].createdAt.timeIntervalSince1970 == 1_700_000_000)
        }
    }

    @Test
    func onlyEmptyResultMayOmitCount() throws {
        #expect(try BlockingTestSupport.list(count: nil).validated(category: .block, page: 1).total == 0)
        #expect(throws: (any Error).self) {
            try BlockingTestSupport.list([BlockingTestSupport.entry()], count: nil).validated(category: .block, page: 1)
        }
        let missing: BlockingListResponseDTO = try BlockingTestSupport.decode(["success": true])
        #expect(throws: (any Error).self) {
            try missing.validated(category: .block, page: 1)
        }
    }

    @Test
    func listRejectsWrongCategoryInvalidRequiredFieldsAndDate() throws {
        for key in ["type", "value", "createDateTime"] {
            var entry = BlockingTestSupport.entry()
            entry.removeValue(forKey: key)
            #expect(throws: (any Error).self) {
                try BlockingTestSupport.list([entry], count: 1)
            }
        }
        for replacement in ["yesterday", -1, 253_402_300_800_000] as [Any] {
            var entry = BlockingTestSupport.entry()
            entry["createDateTime"] = replacement
            #expect(throws: (any Error).self) {
                try BlockingTestSupport.list([entry], count: 1).validated(category: .block, page: 1)
            }
        }
        #expect(throws: (any Error).self) {
            try BlockingTestSupport.list([BlockingTestSupport.entry(.hide)], count: 1).validated(category: .block, page: 1)
        }
        #expect(throws: (any Error).self) {
            try BlockingTestSupport.decode(["success": true, "blocklistCount": "1", "result": []], as: BlockingListResponseDTO.self)
        }
    }

    @Test
    func pageZeroDoesNotClaimCompleteness() throws {
        let page = try BlockingTestSupport.list([BlockingTestSupport.entry()], count: 2).validated(category: .block, page: 0)
        #expect(page.entries.count == 1)
        #expect(page.total == 2)
    }

    @Test
    func blockedTagsAcceptOptionalFlagsAndUseVideoTagLocales() throws {
        var entry = BlockingTestSupport.entry(.tag, value: "42")
        entry["tag"] = [
            "tagId": 42,
            "tagNameList": [
                ["lang": "zht", "tagName": [["name": "標籤"]]],
                ["lang": "zhs", "tagName": [["name": "标签", "isDefault": true]]],
            ],
        ] as [String: Any]
        let page = try BlockingTestSupport.list([entry], count: 1).validated(category: .tag, page: 1)
        let tag = try #require(page.entries.first?.tag)
        #expect(tag.displayName(locale: Locale(identifier: "zh-Hans")) == "标签")
        #expect(tag.displayName(locale: Locale(identifier: "zh-Hant")) == "標籤")
        #expect(tag.originalName == nil)
    }

    @Test
    func tagNamesPreserveWireShapeAndChooseLocaleAndOriginal() throws {
        let tag: VideoTag = try BlockingTestSupport.decode([
            "tagId": 42,
            "tagNameList": [
                ["lang": "en", "tagName": [["name": "English", "isDefault": true, "isOriginalTagName": false]]],
                ["lang": "ja", "tagName": [["name": "原名", "isDefault": true, "isOriginalTagName": true]]]
            ]
        ])
        #expect(tag.displayName(locale: Locale(identifier: "en_US")) == "English")
        #expect(tag.displayName(locale: Locale(identifier: "fr_FR")) == "English")
        #expect(tag.originalName == "原名")
        #expect(try JSONDecoder().decode(VideoTag.self, from: JSONEncoder().encode(tag)) == tag)
    }

    @Test
    func utf16AndSafeIntegerValidation() {
        #expect(BlockingInput.isValidText(String(repeating: "😀", count: 15)))
        #expect(!BlockingInput.isValidText(String(repeating: "😀", count: 16)))
        #expect(!BlockingInput.isValidText("  \n"))
        for input in ["0", "-1", "+1", " 1", "1.0", "９", "9007199254740992"] {
            #expect(BlockingInput.positiveID(input) == nil)
        }
        #expect(BlockingInput.positiveID("42") == 42)
    }
}
