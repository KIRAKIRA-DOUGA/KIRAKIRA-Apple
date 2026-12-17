import Foundation
import Testing
@testable import KIRAKIRA

@Suite
@MainActor
struct DanmakuModelTests {
    @Test
    func missingNullAndEmptyDanmakuDecodeAsEmpty() throws {
        for json in [
            #"{"success":true}"#,
            #"{"success":true,"danmaku":null}"#,
            #"{"success":true,"danmaku":[]}"#,
        ] {
            #expect(try decode(json).danmaku.isEmpty)
        }
    }

    @Test
    func nonemptyDanmakuIsPreserved() throws {
        let response = try decode(##"{"success":true,"danmaku":[{"_id":"example-danmaku","text":"Example","color":"#FFFFFF","fontSize":"medium","mode":"rtl","time":1.5,"enableRainbow":false}]}"##)
        #expect(response.danmaku.count == 1)
        #expect(response.danmaku.first?.text == "Example")
        #expect(response.danmaku.first?.time == 1.5)
    }

    @Test
    func decodingOrdersByPlaybackTimePreservingTiesAndRejectingNegativeTimes() throws {
        let response = try decode(#"""
        {"success":true,"danmaku":[
            {"_id":"later","text":"Later","color":"fff","fontSize":"medium","mode":"rtl","time":8},
            {"_id":"first","text":"First","color":"fff","fontSize":"medium","mode":"ltr","time":0.5},
            {"_id":"invalid","text":"Invalid","color":"fff","fontSize":"medium","mode":"top","time":-1},
            {"_id":"second","text":"Second","color":"fff","fontSize":"medium","mode":"bottom","time":0.5}
        ]}
        """#)
        #expect(response.danmaku.map(\.id) == ["first", "second", "later"])
    }

    @Test
    func refreshingTextUnderTheSameIdentifierChangesTheRenderingInput() throws {
        let json = #"{"success":true,"danmaku":[{"_id":"same","text":"Old","color":"FFF","fontSize":"small","mode":"rtl","time":1}]}"#
        let original = try decode(json)
        let refreshed = try decode(json.replacingOccurrences(of: "Old", with: "New"))
        #expect(original.danmaku != refreshed.danmaku)
    }

    @Test
    func rejectedAndMalformedResponsesDoNotBecomeEmptyContent() {
        for json in [
            #"{"success":false}"#,
            #"{"success":false,"danmaku":[]}"#,
            #"{}"#,
            #"{"success":true,"danmaku":"invalid"}"#,
            #"{"success":true,"danmaku":[{}]}"#,
        ] {
            #expect(throws: (any Error).self) {
                try decode(json)
            }
        }
    }

    private func decode(_ json: String) throws -> DanmakuResponseDTO {
        try JSONDecoder().decode(DanmakuResponseDTO.self, from: Data(json.utf8))
    }
}
