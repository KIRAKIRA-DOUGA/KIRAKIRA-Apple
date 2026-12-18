import Flow
import SwiftUI

struct SearchHistoryView: View {
    @Environment(\.locale) private var locale
    @State private var isConfirmingClear = false
    let viewModel: SearchViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(.searchRecent)
                    .font(.headline)
                Spacer()
                Button(.searchHistoryClear) {
                    isConfirmingClear = true
                }
                .font(.subheadline)
                .confirmationDialog(
                    .searchHistoryClearTitle, isPresented: $isConfirmingClear, titleVisibility: .visible
                ) {
                    Button(.searchHistoryClearAction, role: .destructive) { viewModel.clearHistory() }
                    Button(.actionCancel, role: .cancel) {}
                }
            }
            HFlow(itemSpacing: 8, rowSpacing: 8) {
                ForEach(viewModel.history) { entry in
                    historyChip(entry)
                }
            }
        }
    }

    private func historyChip(_ entry: SearchHistoryEntry) -> some View {
        let title = entry.keyword ?? entry.tags.map { $0.displayName(locale: locale) }.formatted(.list(type: .and))
        return Button {
            viewModel.useHistory(entry)
        } label: {
            Label(title, systemImage: entry.keyword == nil ? "tag" : "magnifyingglass")
                .lineLimit(1)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .tint(.secondary)
        .foregroundStyle(.primary)
        .contextMenu {
            Button(.searchHistoryRemove, systemImage: "trash", role: .destructive) {
                viewModel.removeHistory(entry)
            }
        }
    }
}
