import SwiftUI

struct SceneRootView: View {
    @State private var isSplashVisible = true
    @State private var isSplashFinished = false
    @AppSetting(\.globalColorScheme) private var globalColorScheme

    var body: some View {
        MainView()
            .environment(\.isSplashFinished, isSplashFinished)
            .preferredColorScheme(globalColorScheme.colorScheme)
            .overlay {
                if isSplashVisible {
                    LaunchScreenView {
                        isSplashFinished = true
                        isSplashVisible = false
                    }
                }
            }
    }
}
