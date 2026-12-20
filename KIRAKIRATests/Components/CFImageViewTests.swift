import Kingfisher
import Testing
import UIKit

@testable import KIRAKIRA

@MainActor
struct CFImageViewTests {
    @Test func posterUsesOnlyDecodedVariantsOfTheRequestedImage() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = try ImageCache(name: "posters", cacheDirectoryURL: directory)
        let thumbnail = UIImage()
        let large = UIImage()
        let original = UIImage()
        let key = try #require(CFImageURLBuilder.url(for: "cover", pixelWidth: 480)).cacheKey
        let largeKey = try #require(CFImageURLBuilder.url(for: "cover", pixelWidth: 1080)).cacheKey
        let originalKey = try #require(CFImageURLBuilder.url(for: "cover")).cacheKey
        cache.store(thumbnail, forKey: key, toDisk: false)
        #expect(CFImageView.cachedImage(for: nil, cache: cache) == nil)
        #expect(CFImageView.cachedImage(for: "", cache: cache) == nil)
        #expect(CFImageView.cachedImage(for: "other", cache: cache) == nil)
        #expect(CFImageView.cachedImage(for: "cover", cache: cache) === thumbnail)
        cache.store(large, forKey: largeKey, toDisk: false)
        #expect(CFImageView.cachedImage(for: "cover", cache: cache) === large)
        cache.store(original, forKey: originalKey, toDisk: false)
        #expect(CFImageView.cachedImage(for: "cover", cache: cache) === original)
        cache.clearMemoryCache()
        #expect(CFImageView.cachedImage(for: "cover", cache: cache) == nil)
    }

    @Test func requestedWidthMatchesExactBucketAndOrdersFromPendingToOriginal() {
        #expect(CFImageView.requestedWidth(for: 0, scale: 3) == .pending)
        #expect(CFImageView.requestedWidth(for: 80, scale: 3) == .constrained(240))
        #expect(CFImageView.requestedWidth(for: 81, scale: 3) == .constrained(480))
        #expect(CFImageView.requestedWidth(for: 720, scale: 3) == .constrained(2160))
        #expect(CFImageView.requestedWidth(for: 721, scale: 3) == .original)
        #expect(CFImageView.RequestedWidth.pending < .constrained(240))
        #expect(CFImageView.RequestedWidth.constrained(480) < .constrained(1080))
        #expect(CFImageView.RequestedWidth.constrained(2160) < .original)
    }
}
