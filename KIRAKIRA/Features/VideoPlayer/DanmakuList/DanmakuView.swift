import SwiftUI

struct DanmakuView: View {
    @Environment(AppServices.self) private var services
    let videoId: Int
    let danmakuViewModel: DanmakuViewModel
    let scrollState: PageScrollState<String>
    let isActive: Bool

    var body: some View {
        PageList(
            items: danmakuViewModel.state.value ?? [], state: scrollState,
            revision: danmakuViewModel.contentRevision, isActive: isActive
        ) {
            EmptyView()
        } row: { item in
            HStack {
                Text(item.time, format: .timeInterval)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Spacer()
                Text(item.text)
                    .textSelection(.enabled)
            }
            .padding(.vertical, 10)
        }
        .overlay {
            switch danmakuViewModel.state {
            case .idle, .loading(previous: nil):
                LoadingView()
            case .empty:
                ContentUnavailableView(.videoDanmakuEmpty, systemImage: "text.bubble")
            case .error(let msg):
                ErrorView(errorMessage: msg)
            default:
                EmptyView()
            }
        }
        .animation(.easeInOut(duration: 0.25), value: danmakuViewModel.state)
        .refreshable {
            await danmakuViewModel.fetch(of: videoId, apiService: services.apiService, session: services.auth.session)
        }
    }
}
