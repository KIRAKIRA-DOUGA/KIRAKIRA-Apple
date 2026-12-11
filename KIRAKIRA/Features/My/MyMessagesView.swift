import SwiftUI

struct MyMessagesView: View {
    var body: some View {
        List {
            Section {
                ForEach(1...10, id: \.self) { _ in
                    HStack(spacing: 12) {
                        HStack {
                            Circle()
                                .foregroundStyle(.accent)
                                .frame(width: 10, height: 10)
                            Image("SamplePortrait")
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 50, height: 50)
                                .clipShape(Circle())
                        }
                        VStack(alignment: .leading) {
                            NavigationLink {
                                Text(.messagesSampleConversationTitle).font(.title)
                                Text(.messagesSampleConversationDescription)
                            } label: {
                                LabeledContent {
                                    Text(verbatim: "2025/12/08")
                                        .font(.subheadline)
                                } label: {
                                    Text(.settingsProfileNickname)
                                        .font(.headline)
                                        .fontWeight(.semibold)
                                }
                            }
                            Text(.messagesSampleBody)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(2, reservesSpace: true)
                        }
                    }
                }
                .onDelete(perform: { _ in print("hello") })
            }
            .listSectionSeparator(.hidden)
        }
        .listStyle(.plain)
        .navigationTitle(.messages)
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    MyMessagesView()
}
