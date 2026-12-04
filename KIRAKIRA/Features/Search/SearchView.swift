import SwiftUI

struct SearchView: View {
    let animationNamespace: Namespace.ID
    @State private var searchText: String = ""

    private let columns: [GridItem] = [
        GridItem(.adaptive(minimum: 140), spacing: 10)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(Category.allCases) { category in
                        NavigationLink(value: category) {
                            CategoryCard(name: category.name, icon: category.systemImage, color: category.color)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding()
            }
            .background(Color(UIColor.systemGroupedBackground))
            .navigationTitle(.search)
            .toolbarTitleDisplayMode(.inlineLarge)
            .searchable(text: $searchText)
            .navigationDestination(for: Category.self) { category in
                CategoryVideoListView(category: category, animationNamespace: animationNamespace)
            }
        }
    }
}

private struct CategoryCard: View {
    let name: String
    let icon: String
    let color: Color

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16)
                .foregroundStyle(Color(UIColor.secondarySystemGroupedBackground))
                .frame(minHeight: 100)
            HStack {
                VStack(alignment: .leading) {
                    Image(systemName: icon)
                        .font(.system(size: 25))
                        .opacity(0.8)
                        .foregroundStyle(color)
                    Spacer()
                    Text(name)
                        .bold()
                }
                .padding()
                Spacer()
            }
        }
    }
}

#Preview(traits: .commonPreviewTrait) {
    @Previewable @Namespace var animationNamespace
    SearchView(animationNamespace: animationNamespace)
}
