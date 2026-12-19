import Flow
import SwiftUI

struct VideoDetailActions: View {
    struct Reactions {
        var like = Reaction()
        var dislike = Reaction()
        var collection = Reaction()

        mutating func toggleLike() {
            like.toggle()
            if like.isSelected && dislike.isSelected {
                dislike.toggle()
            }
        }

        mutating func toggleDislike() {
            dislike.toggle()
            if dislike.isSelected && like.isSelected {
                like.toggle()
            }
        }

        mutating func toggleCollection() {
            collection.toggle()
        }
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
    @ScaledMetric(relativeTo: .body) private var symbolSize: CGFloat = 17

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                votes
                favorite
                    .padding(.leading, 8)
                Spacer(minLength: 8)
                tools
            }

            HFlow(itemSpacing: 8, rowSpacing: 8) {
                votes
                favorite
                tools
            }
        }
        .buttonStyle(.borderless)
        .sensoryFeedback(.success, trigger: reactions.like.isSelected) { _, selected in selected }
        .sensoryFeedback(.success, trigger: reactions.collection.isSelected) { _, selected in selected }
        .sensoryFeedback(.impact(weight: .light), trigger: reactions.dislike.isSelected) { _, selected in selected }
    }

    private var votes: some View {
        HStack(spacing: 0) {
            reactionButton(
                .videoLike,
                symbol: "hand.thumbsup",
                reaction: reactions.like,
                usesAccent: true
            ) {
                reactions.toggleLike()
            }

            Divider()
                .frame(height: symbolSize)

            reactionButton(
                .videoDislike,
                symbol: "hand.thumbsdown",
                reaction: reactions.dislike,
                usesAccent: false
            ) {
                reactions.toggleDislike()
            }
        }
        .background(reactionCapsule)
        .clipShape(.capsule)
    }

    private var favorite: some View {
        reactionButton(
            .videoFavorite,
            symbol: "star",
            reaction: reactions.collection,
            usesAccent: true
        ) {
            reactions.toggleCollection()
        }
        .background(reactionCapsule)
        .clipShape(.capsule)
    }

    private var reactionCapsule: some View {
        Capsule()
            .fill(Color(.tertiarySystemFill))
            .padding(.vertical, 3)
    }

    private func reactionButton(
        _ title: LocalizedStringResource,
        symbol: String,
        reaction: Reaction,
        usesAccent: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let isAccented = usesAccent && reaction.isSelected
        return Button {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.15)) {
                action()
            }
        } label: {
            HStack(spacing: 0) {
                Image(systemName: symbol)
                    .font(.system(size: symbolSize, weight: .medium))
                    .symbolVariant(reaction.isSelected ? .fill : .none)
                    .foregroundStyle(isAccented ? Color.accentColor : Color.primary)

                if reaction.count > 0 {
                    Text(reaction.count, format: .number)
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(isAccented ? Color.accentColor : Color.secondary)
                        .contentTransition(.numericText(countsDown: !reaction.isSelected))
                        .fixedSize()
                        .padding(.leading, 4)
                        .transition(reduceMotion ? .identity : .move(edge: .leading).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 13)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
        }
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(reaction.count, format: .number))
        .accessibilityAddTraits(reaction.isSelected ? .isSelected : [])
    }

    private var tools: some View {
        HStack(spacing: 4) {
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
        .foregroundStyle(.primary)
    }

    private func toolLabel(_ title: LocalizedStringResource, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .labelStyle(.iconOnly)
            .font(.system(size: symbolSize, weight: .medium))
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
    }
}

#Preview("Light & Dark", traits: .sizeThatFitsLayout) {
    struct PreviewContainer: View {
        @State private var unselected = VideoDetailActions.Reactions()
        @State private var selected = VideoDetailActions.Reactions(
            like: .init(isSelected: true, count: 1284),
            collection: .init(isSelected: true, count: 356)
        )

        var body: some View {
            VStack(spacing: 20) {
                VideoDetailActions(videoId: 1, title: "Preview", reactions: $unselected)
                VideoDetailActions(videoId: 1, title: "Preview", reactions: $selected)
            }
            .padding()
        }
    }

    return VStack(spacing: 12) {
        PreviewContainer()
            .background(Color(.systemBackground))
            .preferredColorScheme(.light)
        PreviewContainer()
            .background(Color(.systemBackground))
            .preferredColorScheme(.dark)
    }
}
