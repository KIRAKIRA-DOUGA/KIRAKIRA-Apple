import CoreGraphics
import Testing

@testable import KIRAKIRA

@MainActor
struct UserProfilePagesTests {
    private func makeLayout() -> UserProfileScrollLayout {
        var layout = UserProfileScrollLayout()
        layout.headerHeight = 400
        layout.topSafeArea = 100
        layout.bottomSafeArea = 34
        layout.pickerHeight = 52
        layout.containerHeight = 844
        layout.nameBottomInHeader = 280
        return layout
    }

    @Test func partiallyVisibleProfileStaysPut() {
        var layout = makeLayout()
        layout.recordOffset(128, for: .videos)
        let incoming = layout.targetOffset(for: .collections)
        #expect(incoming == 128)
        layout.activate(.collections, offset: incoming)
        #expect(layout.activeTab == .collections)
        #expect(layout.offset == 128)
        #expect(layout.targetOffset(for: .videos) == 128)
    }

    @Test func shortPageKeepsPickerPinnedAndRestoresVideoRow() {
        var layout = makeLayout()
        layout.recordOffset(846.5, for: .videos)
        #expect(layout.isPickerPinned(for: layout.offset))
        let collectionsTarget = layout.targetOffset(for: .collections, maxOffset: layout.collapseDistance)
        #expect(collectionsTarget == 300)
        layout.activate(.collections, offset: collectionsTarget)
        #expect(layout.isPickerPinned(for: layout.offset))
        #expect(layout.targetOffset(for: .videos) == 846.5)
    }

    @Test func revealingProfileResetsIncomingPageToItsStart() {
        var layout = makeLayout()
        layout.recordOffset(1200, for: .videos)
        layout.activate(.collections, offset: layout.targetOffset(for: .collections))
        layout.recordOffset(57, for: .collections)
        #expect(!layout.isPickerPinned(for: layout.offset))
        #expect(layout.targetOffset(for: .videos) == 57)
        layout.activate(.videos, offset: 57)
        #expect(layout.offset == 57)
    }

    @Test func restoringAfterRefreshClampsToAvailableContent() {
        var layout = makeLayout()
        layout.recordOffset(1400, for: .videos)
        layout.activate(.collections, offset: layout.targetOffset(for: .collections))
        #expect(layout.targetOffset(for: .videos, maxOffset: 460) == 460)
    }

    @Test func collapseDistanceAndPickerPinningWithOverscroll() {
        let layout = makeLayout()
        #expect(layout.collapseDistance == 300)
        #expect(layout.pickerY(for: -45) == 445)
        #expect(layout.pickerY(for: 0) == 400)
        #expect(layout.pickerY(for: 150) == 250)
        #expect(layout.pickerY(for: 300) == 100)
        #expect(layout.pickerY(for: 900) == 100)
        #expect(!layout.isPickerPinned(for: -45))
        #expect(!layout.isPickerPinned(for: 299))
        #expect(layout.isPickerPinned(for: 299.6))
        #expect(layout.isPickerPinned(for: 300))
        #expect(layout.isPickerPinned(for: 900))
    }

    @Test func headerPositionAndBannerStretch() {
        let layout = makeLayout()
        #expect(layout.headerY(for: -60) == 0)
        #expect(layout.headerFrameHeight(for: -60) == 460)
        #expect(layout.headerY(for: 0) == 0)
        #expect(layout.headerFrameHeight(for: 0) == 400)
        #expect(layout.headerY(for: 300) == -300)
        #expect(layout.headerFrameHeight(for: 300) == 400)
        #expect(layout.headerY(for: 500) == -500)
        #expect(layout.bannerStretch(for: -60) == 60)
        #expect(layout.bannerStretch(for: 0) == 0)
        #expect(layout.bannerStretch(for: 120) == 0)
    }

    @Test func navigationTitleThreshold() {
        var layout = makeLayout()
        #expect(!layout.showsNavigationTitle(for: 179))
        #expect(layout.showsNavigationTitle(for: 180))
        #expect(layout.showsNavigationTitle(for: 400))

        layout.nameBottomInHeader = 0
        #expect(!layout.showsNavigationTitle(for: 0))
        #expect(!layout.showsNavigationTitle(for: 400))
    }

    @Test func headerFeatherProgress() {
        let layout = makeLayout()
        #expect(layout.bannerHeight == 200)
        #expect(layout.headerFeatherProgress(for: -50) == 0)
        #expect(layout.headerFeatherProgress(for: 0) == 0)
        #expect(layout.headerFeatherProgress(for: 60) == 0)
        #expect(layout.headerFeatherProgress(for: 80) == 0.5)
        #expect(layout.headerFeatherProgress(for: 100) == 1)
        #expect(layout.headerFeatherProgress(for: 250) == 1)
    }

    @Test func minTabContentHeightAndClamping() {
        var layout = makeLayout()
        #expect(layout.minTabContentHeight == 658)
        layout.containerHeight = 100
        #expect(layout.minTabContentHeight == 0)
    }
}
