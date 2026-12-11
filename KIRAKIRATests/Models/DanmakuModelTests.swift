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
