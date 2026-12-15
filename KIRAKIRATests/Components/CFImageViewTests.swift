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
        let key = try #require(CFImageURLBuilder.url(for: "cover", pixelWidth: 480)).cacheKey
        let largeKey = try #require(CFImageURLBuilder.url(for: "cover", pixelWidth: 1080)).cacheKey
        cache.store(thumbnail, forKey: key, toDisk: false)
        #expect(CFImageView.cachedImage(for: nil, cache: cache) == nil)
        #expect(CFImageView.cachedImage(for: "", cache: cache) == nil)
        #expect(CFImageView.cachedImage(for: "other", cache: cache) == nil)
        #expect(CFImageView.cachedImage(for: "cover", cache: cache) === thumbnail)
        cache.store(large, forKey: largeKey, toDisk: false)
        #expect(CFImageView.cachedImage(for: "cover", cache: cache) === large)
        cache.clearMemoryCache()
        #expect(CFImageView.cachedImage(for: "cover", cache: cache) == nil)
    }
}
