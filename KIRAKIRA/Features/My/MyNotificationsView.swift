import SwiftUI

struct MyNotificationsView: View {
    let animationNamespace: Namespace.ID

    var body: some View {
        List {
            Section {
                ForEach(1...2, id: \.self) { _ in
                    VStack(alignment: .leading) {
                        LabeledContent {
                            Text(verbatim: "2025/12/08")
                                .font(.subheadline)
                        } label: {
                            Text(.settingsProfileNickname)
                                .font(.headline)
                                .fontWeight(.semibold)
                        }
                        .padding(.trailing, 22)
                        Text(.notificationsSampleBody)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                VStack(alignment: .leading) {
                    NavigationLink {
                        UserView(animationNamespace: animationNamespace)
                    } label: {
                        LabeledContent {
                            Text(verbatim: "2025/12/08")
                                .font(.subheadline)
                        } label: {
                            Text(.notificationsSampleLinkTitle)
                                .font(.headline)
                                .fontWeight(.semibold)
                        }
                    }
                    Text(.notificationsSampleLinkBody)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .listSectionSeparator(.hidden)
        }
        .listStyle(.plain)
        .navigationTitle(.notifications)
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    @Previewable @Namespace var animationNamespace
    MyNotificationsView(animationNamespace: animationNamespace)
}
