import SwiftUI

struct MyHistoryView: View {
    let animationNamespace: Namespace.ID

    @Environment(\.calendar) private var calendar
    @Environment(\.openVideo) private var openVideo
    @Environment(\.presentLogin) private var presentLogin
    @Environment(AppServices.self) private var services

    @State private var searchText = ""

    private var authManager: AuthManager { services.auth }
    private var historyManager: BrowsingHistoryManager { services.history }

    private var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var separatorLeadingInset: CGFloat {
        HistoryVideoItemView.thumbnailWidth + HistoryVideoItemView.contentSpacing
    }

    var body: some View {
        Group {
            if !authManager.isAuthenticated {
                loginUnavailableView
            } else {
                historyContent
                    .searchable(text: $searchText, prompt: Text(.search))
                    .refreshable {
                        await historyManager.fetch()
                    }
            }
        }
        .navigationTitle(.userHistory)
        #if !os(macOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
        .task(id: authManager.session.snapshot.id) {
            await historyManager.fetch()
        }
    }

    @ViewBuilder
    private var historyContent: some View {
        switch historyManager.state {
        case .idle, .loading(previous: nil):
            LoadingView()
        case .success(let items), .loading(previous: .some(let items)):
            let sections = HistoryDaySection.sections(
                from: items,
                matching: searchText,
                calendar: calendar
            )
            if sections.isEmpty {
                emptyHistoryView(isSearching: isSearching)
            } else {
                historyList(sections: sections)
            }
        case .empty:
            emptyHistoryView(isSearching: false)
        case .error(let message):
            ErrorView(errorMessage: message)
        }
    }

    private var loginUnavailableView: some View {
        ContentUnavailableView {
            Label(.userHistory, systemImage: "clock.arrow.trianglehead.counterclockwise.rotate.90")
        } description: {
            Text(.historyLoginPrompt)
        } actions: {
            Button(.logIn, action: openLogin)
                .buttonStyle(.borderedProminent)
        }
    }

    private func emptyHistoryView(isSearching: Bool) -> some View {
        let title: LocalizedStringResource = isSearching ? .historyNoSearchResults : .historyEmpty
        let description: LocalizedStringResource = isSearching ? .historyTryOtherKeywords : .historyEmptyDescription

        return ContentUnavailableView {
            Label(title, systemImage: isSearching ? "magnifyingglass" : "clock")
        } description: {
            Text(description)
        }
    }

    private func historyList(sections: [HistoryDaySection]) -> some View {
        List {
            ForEach(sections) { section in
                Section {
                    ForEach(section.items) { item in
                        Button {
                            play(item)
                        } label: {
                            HistoryVideoItemView(item: item)
                                .matchedTransitionSource(
                                    id: AnimationTransitionSource.video(item.videoId),
                                    in: animationNamespace
                                )
                        }
                        .buttonStyle(.plain)
                        .alignmentGuide(.listRowSeparatorLeading) { _ in
                            separatorLeadingInset
                        }
                    }
                } header: {
                    Text(section.date, format: .smartDate)
                }
            }
        }
        .listStyle(.plain)
    }

    private func openLogin() {
        presentLogin()
    }

    private func play(_ item: BrowsingHistoryItem) {
        openVideo(videoId: item.videoId, transitionSource: .video(item.videoId))
    }
}

#Preview(traits: .commonPreviewTrait) {
    @Previewable @Namespace var animationNamespace

    NavigationStack {
        MyHistoryView(animationNamespace: animationNamespace)
    }
}
