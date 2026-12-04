import SwiftUI

struct ProfileToolbarItem: ToolbarContent {
    @Environment(\.selectTab) private var selectTab
    @Environment(AppServices.self) private var services
    private var authManager: AuthManager { services.auth }

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button(action: { selectTab(.me) }) {
                if authManager.isAuthenticated {
                    UserAvatarView(imageId: authManager.currentAccount?.avatar)
                        .frame(width: 32, height: 32)
                } else {
                    Image(systemName: "person.crop.circle")
                }
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .buttonSizing(.fitted)
        }
        .sharedBackgroundVisibility(.hidden)
    }
}
