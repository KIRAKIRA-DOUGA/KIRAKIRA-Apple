import Kingfisher
import SwiftUI
import UIKit

struct ProfileToolbarItem: ToolbarContent {
    @Environment(AppServices.self) private var services

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            ProfileButton(
                isAuthenticated: services.auth.isAuthenticated,
                avatarID: services.auth.currentAccount?.avatar
            )
        }
        .contentMarginsRemoved()
        .sharedBackgroundVisibility(.hidden)
    }
}

private struct ProfileButton: UIViewRepresentable {
    @Environment(\.selectTab) private var selectTab
    @Environment(\.displayScale) private var displayScale

    let isAuthenticated: Bool
    let avatarID: String?

    private static let avatarSize: CGFloat = 38

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> UIButton {
        var configuration = UIButton.Configuration.glass()
        configuration.cornerStyle = .capsule
        configuration.contentInsets = .zero

        let coordinator = context.coordinator
        let action = UIAction { _ in coordinator.selectTab(.me) }
        return UIButton(configuration: configuration, primaryAction: action)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIButton, context: Context) -> CGSize? {
        CGSize(width: 44, height: 44)
    }

    func updateUIView(_ button: UIButton, context: Context) {
        let coordinator = context.coordinator
        coordinator.selectTab = selectTab
        let accessibilityLabel = String(localized: .maintabMy)
        if button.accessibilityLabel != accessibilityLabel {
            button.accessibilityLabel = accessibilityLabel
        }

        let width = CFImageView.requestedWidth(for: Self.avatarSize, scale: displayScale)
        let url = isAuthenticated ? CFImageURLBuilder.url(for: avatarID, pixelWidth: width.pixelWidth) : nil
        let nextState = AvatarState(isAuthenticated: isAuthenticated, url: url, displayScale: displayScale)
        guard coordinator.avatarState != nextState else { return }

        coordinator.avatarTask?.cancel()
        coordinator.avatarState = nextState
        button.configuration?.image = UIImage(
            systemName: isAuthenticated ? "person.crop.circle.fill" : "person.crop.circle")
        guard let url else { return }

        // UIKit moves the configured image with the glass during a drag. A separate subview stays put.
        coordinator.avatarTask = Task { [weak button, displayScale] in
            guard let result = try? await KingfisherManager.shared.retrieveImage(with: url), !Task.isCancelled else {
                return
            }
            guard let avatar = Self.avatarImage(result.image, scale: displayScale) else { return }
            button?.configuration?.image = avatar
        }
    }

    private static func avatarImage(_ image: UIImage, scale: CGFloat) -> UIImage? {
        let minSide = min(image.size.width, image.size.height)
        guard minSide > 0 else { return nil }
        let size = CGSize(width: avatarSize, height: avatarSize)
        let factor = avatarSize / minSide
        let width = image.size.width * factor
        let height = image.size.height * factor
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            UIBezierPath(ovalIn: CGRect(origin: .zero, size: size)).addClip()
            image.draw(
                in: CGRect(x: (avatarSize - width) / 2, y: (avatarSize - height) / 2, width: width, height: height))
        }.withRenderingMode(.alwaysOriginal)
    }

    static func dismantleUIView(_ button: UIButton, coordinator: Coordinator) {
        coordinator.avatarTask?.cancel()
    }

    struct AvatarState: Equatable {
        let isAuthenticated: Bool
        let url: URL?
        let displayScale: CGFloat
    }

    final class Coordinator {
        var selectTab: SelectTabAction = .noop
        var avatarState: AvatarState?
        var avatarTask: Task<Void, Never>?
    }
}
