import SwiftUI

struct ProfileToolbarItem: ToolbarContent {
    @Environment(\.selectTab) private var selectTab
    @Environment(AppServices.self) private var services
    private var authManager: AuthManager { services.auth }

    var body: some ToolbarContent {
        if authManager.isAuthenticated {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    selectTab(.me)
                } label: {
                    UserAvatarView(imageId: authManager.currentAccount?.avatar)
                        .frame(width: 36, height: 36)
                }
                .accessibilityLabel(.maintabMy)
            }
            .contentMarginsRemoved()
        } else {
            ToolbarItem(placement: .topBarTrailing) {
                Button(.maintabMy, systemImage: "person.crop.circle") {
                    selectTab(.me)
                }
            }
        }
    }
}
