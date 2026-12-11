import Foundation
import Testing
@testable import KIRAKIRA

@Suite
struct ShareURLTests {
    @Test
    func linksMatchAndroidClient() {
        #expect(ShareURL.profile(uid: 42).absoluteString == "https://kirakira.moe/user/42")
        #expect(ShareURL.video(id: 7).absoluteString == "https://kirakira.moe/video/kv7")
    }
}
