import SwiftUI

extension EnvironmentValues {
    /// Whether the scene's launch splash overlay has finished its reveal transition.
    /// Defaults to `true` so isolated view previews render immediately.
    @Entry var isSplashFinished = true

    /// Presents the video player for the requested video and zoom transition source.
    @Entry var openVideo: OpenVideoAction = .noop

    /// Presents the authentication sheet from the active presentation context.
    @Entry var presentLogin: PresentLoginAction = .noop

    /// Switches the active top-level tab in `MainView`.
    @Entry var selectTab: SelectTabAction = .noop
}
