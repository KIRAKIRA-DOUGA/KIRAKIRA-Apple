import SwiftUI

struct TagView: View {
    @Environment(AppServices.self) private var services
    let tag: VideoTag
    private let injectedViewModel: TagViewModel?

    init(tag: VideoTag, viewModel: TagViewModel? = nil) {
        self.tag = tag
        self.injectedViewModel = viewModel
    }

    var body: some View {
        TagContentView(tag: tag, services: services, injectedViewModel: injectedViewModel)
            .id(services.auth.session.sessionID)
    }
}

private struct TagContentView: View {
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var viewModel: TagViewModel
    @State private var isShowingNames = false
    @Namespace private var animationNamespace

    init(tag: VideoTag, services: AppServices, injectedViewModel: TagViewModel?) {
        viewModel = injectedViewModel ?? TagViewModel(tag: tag, apiService: services.apiService, session: services.auth.session)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                    .padding(.horizontal)
                if let message = viewModel.tag.errorMessage ?? viewModel.tagRefreshError {
                    ErrorView(errorMessage: message)
                        .refreshable { await viewModel.loadTag() }
                } else if case .empty = viewModel.tag {
                    Text(.tagNotFound).foregroundStyle(.secondary).padding(.horizontal)
                }

                Group {
                    if let count = viewModel.videos.value?.count {
                        Text(.tagVideoCount(count: count))
                    } else {
                        Text(.tagRelatedVideos)
                    }
                }
                .font(.headline)
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal)

                if let message = viewModel.videoRefreshError {
                    ErrorView(errorMessage: message)
                        .refreshable { await viewModel.loadVideos() }
                }
                videos
            }
            .padding(.vertical)
        }
        .scrollBounceBehavior(.always, axes: .vertical)
        .background(Color(.systemBackground).ignoresSafeArea())
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: viewModel.videos)
        .navigationTitle(.tagTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if viewModel.tag.value != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(.tagNames, systemImage: "info.circle") { isShowingNames = true }
                }
            }
        }
        .sheet(isPresented: $isShowingNames) {
            if let tag = viewModel.tag.value { TagNamesSheet(tag: tag) }
        }
        .task {
            await viewModel.load()
        }
        .refreshable {
            await viewModel.load()
        }
    }

    private var header: some View {
        let name = viewModel.tag.value?.displayName(locale: locale) ?? "#\(viewModel.tagID)"
        return VStack(alignment: .leading, spacing: 6) {
            Label {
                Text(verbatim: name)
            } icon: {
                Image(systemName: "tag.fill")
                    .font(.title2)
            }
            .font(.largeTitle.bold())
            .foregroundStyle(.accent)
            .labelIconToTitleSpacing(10)
            .accessibilityAddTraits(.isHeader)

            if let original = viewModel.tag.value?.originalName, original != name {
                Text(verbatim: original)
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
        }
        .textSelection(.enabled)
    }

    @ViewBuilder
    private var videos: some View {
        switch viewModel.videos {
        case .idle, .loading(previous: .none):
            LoadingView()
                .frame(maxWidth: .infinity, minHeight: 280)
        case .success(let items), .loading(previous: .some(let items)):
            VideoListView(videos: items.map { VideoCardItem($0) }, animationNamespace: animationNamespace, isEmbedded: true)
        case .empty:
            ContentUnavailableView {
                Label(.tagVideosEmpty, systemImage: "tag")
            }
            .frame(minHeight: 280)
        case .error(let message):
            ErrorView(errorMessage: message)
                .refreshable { await viewModel.loadVideos() }
                .frame(minHeight: 280)
        }
    }
}

private struct PreviewTagService: TagDetailServiceProtocol {
    let value: VideoTag
    func tag(id: Int) async throws -> VideoTag? { value }
    func searchVideos(tagIDs: [Int]) async throws -> [ThumbVideoItem] { [] }
}

#Preview(traits: .commonPreviewTrait) {
    let tag = VideoTag(tagId: 1, tagNameList: [
        .init(lang: "zhs", tagName: [.init(name: "我的世界", isDefault: true)]),
        .init(lang: "en", tagName: [.init(name: "Minecraft", isDefault: true, isOriginalTagName: true)]),
    ])
    NavigationStack {
        TagView(tag: tag, viewModel: TagViewModel(tag: tag, service: PreviewTagService(value: tag)))
    }
}
