import SwiftUI

struct CommentsView<Header: View>: View {
    @Environment(AppServices.self) private var services
    let videoId: Int
    let commentViewModel: CommentViewModel
    @Binding var sendContent: String
    let scrollState: PageScrollState<String>
    let isActive: Bool
    let onOpenUser: (Int) -> Void
    private let header: Header

    init(
        videoId: Int,
        commentViewModel: CommentViewModel,
        sendContent: Binding<String>,
        scrollState: PageScrollState<String>,
        isActive: Bool,
        onOpenUser: @escaping (Int) -> Void = { _ in },
        @ViewBuilder header: () -> Header = { EmptyView() }
    ) {
        self.videoId = videoId
        self.commentViewModel = commentViewModel
        self._sendContent = sendContent
        self.scrollState = scrollState
        self.isActive = isActive
        self.onOpenUser = onOpenUser
        self.header = header()
    }

    private func sendComment() {
        sendContent = ""
    }

    var body: some View {
        scrollContent
            .overlay {
                switch commentViewModel.state {
                case .idle, .loading(previous: nil):
                    LoadingView()
                case .empty:
                    ContentUnavailableView(.videoCommentsEmpty, systemImage: "bubble")
                case .error(let msg):
                    ErrorView(errorMessage: msg)
                default:
                    EmptyView()
                }
            }
            .animation(.easeInOut(duration: 0.25), value: commentViewModel.state)
            .refreshable {
                await commentViewModel.fetch(
                    of: videoId, apiService: services.apiService, session: services.auth.session)
            }
            .safeAreaBar(edge: .bottom, spacing: 0) {
                SendTextField(
                    text: $sendContent,
                    prompt: .comment,
                    onSend: { sendComment() },
                    showAddButton: true,
                    isActive: isActive
                )
            }
            .ignoresSafeArea(.container, edges: .bottom)
            .scrollDismissesKeyboard(.interactively)
    }

    private var scrollContent: some View {
        PageList(
            items: commentViewModel.state.value ?? [], state: scrollState,
            revision: commentViewModel.contentRevision, isActive: isActive
        ) {
            header
        } row: { comment in
            CommentItemView(comment: comment, onOpenUser: onOpenUser)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 12)
        }
    }
}

#Preview(traits: .commonPreviewTrait) {
    @Previewable @State var commentViewModel = CommentViewModel()
    @Previewable @State var draft = ""
    @Previewable @State var scrollState = PageScrollState<String>()
    NavigationStack {
        CommentsView(
            videoId: 1, commentViewModel: commentViewModel, sendContent: $draft,
            scrollState: scrollState, isActive: true
        )
    }

}
