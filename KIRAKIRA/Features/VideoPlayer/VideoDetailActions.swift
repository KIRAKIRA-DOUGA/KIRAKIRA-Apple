import Flow
import SwiftUI

struct VideoDetailActions: View {
    struct Reactions {
        var like = Reaction()
        var dislike = Reaction()
        var collection = Reaction()
    }

    struct Reaction {
        private(set) var isSelected = false
        private(set) var count = 0

        mutating func toggle() {
            isSelected.toggle()
            count += isSelected ? 1 : -1
        }
    }

    let videoId: Int
    let title: String
    @Binding var reactions: Reactions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var symbolSize: CGFloat = 18

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                votes
                favorite
                    .padding(.leading, 8)
                Spacer(minLength: 4)
                tools
            }

            HFlow(itemSpacing: 8, rowSpacing: 4) {
                votes
                favorite
                tools
            }
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.success, trigger: reactions.like.isSelected) { _, selected in selected }
        .sensoryFeedback(.success, trigger: reactions.collection.isSelected) { _, selected in selected }
    }

    private var votes: some View {
        HStack(spacing: 0) {
            reactionButton(.videoLike, symbol: "hand.thumbsup", reaction: $reactions.like)
            Divider().frame(height: symbolSize)
            reactionButton(.videoDislike, symbol: "hand.thumbsdown", reaction: $reactions.dislike)
        }
        .background(capsule)
    }

    private var favorite: some View {
        reactionButton(.videoFavorite, symbol: "star", reaction: $reactions.collection)
            .background(capsule)
    }

    private var capsule: some View {
        Capsule()
            .fill(Color(.tertiarySystemFill))
            .padding(.vertical, 3)
    }

    private func reactionButton(
        _ title: LocalizedStringResource,
        symbol: String,
        reaction: Binding<Reaction>
    ) -> some View {
        let value = reaction.wrappedValue
        return Button {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
                reaction.wrappedValue.toggle()
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: symbolSize, weight: .medium))
                    .symbolVariant(value.isSelected ? .fill : .none)
                    .foregroundStyle(value.isSelected ? .accent : .primary)
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))

                if value.count > 0 {
                    Text(value.count, format: .number)
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
            }
            .padding(.horizontal, symbolSize / 4)
            .padding(.vertical, 10)
            .frame(minWidth: 46, minHeight: 44)
            .contentShape(.rect)
        }
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(value.count, format: .number))
        .accessibilityAddTraits(value.isSelected ? .isSelected : [])
    }

    private var tools: some View {
        HStack(spacing: 0) {
            Button(action: {}) {
                toolLabel(.download, symbol: "arrow.down")
            }

            ShareLink(item: ShareURL.video(id: videoId), preview: SharePreview(title)) {
                toolLabel(.share, symbol: "square.and.arrow.up")
            }

            Menu {
                Button(.report, systemImage: "exclamationmark.bubble", action: {})
                Button(.checkThumbnail, systemImage: "photo", action: {})
            } label: {
                toolLabel(.menuMore, symbol: "ellipsis")
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
        }
    }

    private func toolLabel(_ title: LocalizedStringResource, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .labelStyle(.iconOnly)
            .font(.system(size: symbolSize, weight: .medium))
            .foregroundStyle(.primary)
            .padding(.horizontal, 8)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
    }
}
