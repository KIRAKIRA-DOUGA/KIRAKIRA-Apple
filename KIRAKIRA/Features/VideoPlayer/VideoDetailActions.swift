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

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                Button(action: {}) {  // 使用我认为最扯淡但是居然真的可行的方式实现连体按钮
                    HStack(spacing: 24) {
                        Button(action: { reactions.like.toggle() }) {
                            Image(systemName: "hand.thumbsup")
                                .symbolVariant(reactions.like.isSelected ? .fill : .none)
                                .frame(width: 20, height: 20)

                            Text(reactions.like.count, format: .number)
                                .contentTransition(.numericText(value: Double(reactions.like.count)))
                        }
                        .foregroundStyle(reactions.like.isSelected ? .accent : .primary)
                        .sensoryFeedback(.success, trigger: reactions.like.isSelected) { oldValue, newValue in
                            return newValue
                        }

                        Button(action: { reactions.dislike.toggle() }) {
                            Image(systemName: "hand.thumbsdown")
                                .symbolVariant(reactions.dislike.isSelected ? .fill : .none)
                                .frame(width: 20, height: 20)

                            Text(reactions.dislike.count, format: .number)
                                .contentTransition(.numericText(value: Double(-reactions.dislike.count)))
                        }
                        .foregroundStyle(reactions.dislike.isSelected ? .accent : .primary)
                    }.buttonStyle(.plain)
                }

                Button(action: { reactions.collection.toggle() }) {
                    Image(systemName: "star")
                        .symbolVariant(reactions.collection.isSelected ? .fill : .none)
                        .frame(width: 20, height: 20)

                    Text(reactions.collection.count, format: .number)
                        .contentTransition(.numericText(value: Double(reactions.collection.count)))
                }
                .foregroundStyle(reactions.collection.isSelected ? .accent : .primary)
                .sensoryFeedback(.success, trigger: reactions.collection.isSelected) { oldValue, newValue in
                    return newValue
                }

                Group {
                    Button(action: {}) {
                        Label(.download, systemImage: "arrow.down")
                            .frame(width: 20, height: 20)
                    }

                    ShareLink(item: ShareURL.video(id: videoId), preview: SharePreview(title)) {
                        Label(.share, systemImage: "square.and.arrow.up")
                            .frame(width: 20, height: 20)
                    }

                    Menu {
                        Button(.report, systemImage: "exclamationmark.bubble", action: {})
                        Button(.checkThumbnail, systemImage: "photo", action: {})
                    } label: {
                        Label(.menuMore, systemImage: "ellipsis")
                            .frame(width: 20, height: 20)
                    }
                }
                .labelStyle(.iconOnly)
                .buttonBorderShape(.circle)
            }
            .monospacedDigit()
            .contentTransition(.symbolEffect(.replace.offUp.byLayer))
            .buttonStyle(.bordered)
            .foregroundStyle(.primary)
        }
        .scrollClipDisabled()
    }
}
