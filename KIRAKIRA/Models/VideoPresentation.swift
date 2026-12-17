struct VideoPresentation: Identifiable {
    let videoId: Int
    var source: VideoCardSource?
    var posterImageID: String?

    var id: Int { videoId }
}
