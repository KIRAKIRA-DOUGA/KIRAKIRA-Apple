import SwiftUI

struct SceneRootView: View {
    @State private var navigation = GlobalStateManager()
    @State private var isSplashShowing = true
    @State private var isSplashVisible = true
    @State private var isSplashHitAllowed = true
    @AppSetting(\.globalColorScheme) private var globalColorScheme

    var body: some View {
        MainView()
            .environment(navigation)
            .preferredColorScheme(globalColorScheme.colorScheme)
            .overlay {
                if isSplashVisible {
                    LaunchScreenView(isShowing: isSplashShowing, isHitAllowed: isSplashHitAllowed)
                }
            }
            .task {
                // Scene-owned, cancellable sequencing preserves the existing splash timings.
                do {
                    try await Task.sleep(for: .milliseconds(250))
                    isSplashShowing = false
                    try await Task.sleep(for: .milliseconds(300))
                    isSplashHitAllowed = false
                    try await Task.sleep(for: .milliseconds(300))
                    navigation.isSplashFinished = true
                    try await Task.sleep(for: .milliseconds(400))
                    isSplashVisible = false
                } catch is CancellationError {
                    isSplashShowing = false
                    isSplashHitAllowed = false
                    navigation.isSplashFinished = true
                    isSplashVisible = false
                } catch {
                    return
                }
            }
    }
}
