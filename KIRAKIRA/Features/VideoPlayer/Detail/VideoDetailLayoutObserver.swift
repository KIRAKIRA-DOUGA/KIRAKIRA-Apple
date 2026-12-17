import SwiftUI

struct VideoDetailLayoutObserver: ViewModifier {
    @Binding var hasDeviceHinge: Bool
    @Binding var isPortrait: Bool
    @Binding var isCompactLandscape: Bool

    func body(content: Content) -> some View {
        content
            .onHingeChange { _, newContext in
                hasDeviceHinge = newContext.hinge != nil
            }
            .modifier(
                VideoPlaybackGeometryObserver { isLandscape, compactLandscape in
                    isPortrait = !isLandscape
                    isCompactLandscape = compactLandscape
                }
            )
    }
}
