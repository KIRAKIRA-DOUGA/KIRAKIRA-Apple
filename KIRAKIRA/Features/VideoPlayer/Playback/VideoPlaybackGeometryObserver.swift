import SwiftUI

struct VideoPlaybackGeometryObserver: ViewModifier {
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var isLandscape: Bool?
    let onChange: (_ isLandscape: Bool, _ isCompactLandscape: Bool) -> Void

    func body(content: Content) -> some View {
        content.onGeometryChange(for: Bool?.self) { geometry in
            guard geometry.size.width > 0, geometry.size.height > 0 else { return nil }
            let width = geometry.size.width + geometry.safeAreaInsets.leading + geometry.safeAreaInsets.trailing
            let height = geometry.size.height + geometry.safeAreaInsets.top + geometry.safeAreaInsets.bottom
            return width > height
        } action: { newValue in
            guard let newValue else { return }
            isLandscape = newValue
            reportLayout()
        }
        .onChange(of: verticalSizeClass) { reportLayout() }
    }

    private func reportLayout() {
        guard let isLandscape else { return }
        onChange(isLandscape, isLandscape && verticalSizeClass == .compact)
    }
}
