import SwiftUI

struct MyCollectionsView: View {
    var body: some View {
        ContentUnavailableView(.featureNotAvailableYet, systemImage: "star")
            .navigationTitle(.userCollections)
        #if !os(macOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

#Preview {
    MyCollectionsView()
}
