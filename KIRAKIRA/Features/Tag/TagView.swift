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
    }
}

private struct TagContentView: View {
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let services: AppServices
    @State private var viewModel: TagViewModel
    @State private var isShowingNames = false
    @Namespace private var animationNamespace

    init(tag: VideoTag, services: AppServices, injectedViewModel: TagViewModel?) {
        self.services = services
        viewModel = injectedViewModel ?? TagViewModel(tag: tag, apiService: services.apiService, session: services.auth.session)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                    .padding(.horizontal)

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
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isShowingNames = true
                } label: {
                    Label(.tagNames, systemImage: "info.circle")
                }
            }
        }
        .sheet(isPresented: $isShowingNames) {
            TagNamesSheet(tag: viewModel.tag)
        }
        .task(id: services.auth.session.snapshot.id) {
            await viewModel.load()
        }
        .refreshable {
            await viewModel.load()
        }
    }

    private var header: some View {
        let name = viewModel.tag.displayName(locale: locale)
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

            if let original = viewModel.tag.originalName, original != name {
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
            VideoListView(videos: items, animationNamespace: animationNamespace, isEmbedded: true)
        case .empty:
            ContentUnavailableView {
                Label(.tagVideosEmpty, systemImage: "tag")
            }
            .frame(minHeight: 280)
        case .error(let message):
            ErrorView(errorMessage: message)
                .frame(minHeight: 280)
        }
    }
}

private struct TagNamesSheet: View {
    let tag: VideoTag
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    var body: some View {
        NavigationStack {
            List {
                if tag.tagNameList.isEmpty {
                    Text(.tagNamesEmpty)
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(tag.tagNameList.enumerated()), id: \.offset) { _, group in
                    Section {
                        if group.tagName.isEmpty {
                            Text(.tagNamesEmpty)
                                .foregroundStyle(.secondary)
                        }
                        ForEach(Array(group.tagName.enumerated()), id: \.offset) { _, name in
                            row(for: name)
                        }
                    } header: {
                        Text(verbatim: languageName(for: group.lang))
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(.tagNames)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(for name: VideoTag.Name) -> some View {
        let trimmed = name.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return HStack(spacing: 8) {
            if trimmed.isEmpty {
                Text(.tagNameMissing)
                    .foregroundStyle(.secondary)
            } else {
                Text(verbatim: trimmed)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 8)
            if name.isDefault {
                badge(Text(.tagDefaultName))
            }
            if name.isOriginalTagName {
                badge(Text(.tagOriginalName))
            }
        }
    }

    private func badge(_ text: Text) -> some View {
        text
            .font(.caption.weight(.medium))
            .foregroundStyle(.accent)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.accentColor.opacity(0.15), in: Capsule())
    }

    private func languageName(for code: String) -> String {
        switch code.lowercased() {
        case "other":
            return String(localized: .tagOtherLanguage)
        case "zhs":
            return locale.localizedString(forIdentifier: "zh-Hans") ?? code
        case "zht":
            return locale.localizedString(forIdentifier: "zh-Hant") ?? code
        default:
            return locale.localizedString(forIdentifier: code) ?? code
        }
    }
}

private struct PreviewTagService: VideoSearchServiceProtocol {
    func searchVideos(keyword: String) async throws -> [ThumbVideoItem] { [] }
    func searchVideos(tagIDs: [Int]) async throws -> [ThumbVideoItem] { [] }
    func searchTags(query: String) async throws -> [VideoTag] { [] }
}

#Preview(traits: .commonPreviewTrait) {
    let tag = VideoTag(tagId: 1, tagNameList: [
        .init(lang: "zhs", tagName: [.init(name: "我的世界", isDefault: true)]),
        .init(lang: "en", tagName: [.init(name: "Minecraft", isDefault: true, isOriginalTagName: true)]),
    ])
    NavigationStack {
        TagView(tag: tag, viewModel: TagViewModel(tag: tag, service: PreviewTagService()))
    }
}
