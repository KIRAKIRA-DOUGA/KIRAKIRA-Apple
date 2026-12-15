import Testing

@testable import KIRAKIRA

@MainActor
struct UserProfilePagesTests {
    private func makeScroll() -> UserPageOffsets {
        let scroll = UserPageOffsets()
        scroll.headerHeight = 300
        scroll.viewport = 650
        scroll.heights = [.videos: 2500, .collections: 240]
        return scroll
    }

    @Test func partiallyVisibleProfileStaysPut() {
        let scroll = makeScroll()
        scroll.offset = 128
        #expect(scroll.settle(on: .collections) == nil)
        #expect(scroll.visible == .collections)
        #expect(scroll.offset == 128)
        #expect(scroll.settle(on: .videos) == nil)
        #expect(scroll.offset == 128)
    }

    @Test func shortPageKeepsPickerPinnedAndRestoresVideoRow() {
        let scroll = makeScroll()
        scroll.offset = 846.5
        #expect(scroll.depth(for: .videos) == 546.5)
        #expect(scroll.depth(for: .collections) == 0)
        #expect(scroll.settle(on: .collections) == 300)
        #expect(scroll.depth(for: .videos) == 546.5)
        #expect(scroll.settle(on: .collections) == nil)
        #expect(scroll.settle(on: .videos) == 846.5)
    }

    @Test func revealingProfileResetsIncomingPageToItsStart() {
        let scroll = makeScroll()
        scroll.offset = 1200
        _ = scroll.settle(on: .collections)
        scroll.offset = 57
        #expect(scroll.depth(for: .videos) == 0)
        #expect(scroll.settle(on: .videos) == nil)
        #expect(scroll.offset == 57)
    }

    @Test func restoringAfterRefreshClampsToAvailableContent() {
        let scroll = makeScroll()
        scroll.offset = 1400
        _ = scroll.settle(on: .collections)
        scroll.heights[.videos] = 810
        #expect(scroll.depth(for: .videos) == 160)
        #expect(scroll.settle(on: .videos) == 460)
    }
}
