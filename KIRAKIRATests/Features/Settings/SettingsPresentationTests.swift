import SwiftUI
import Testing
import UIKit

@testable import KIRAKIRA

@MainActor
struct SettingsPresentationTests {
    @Test
    func settingsSheetProvidesServicesToAccountSwitcher() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let services = AppServices(
            apiService: AuthTestAPIService(),
            credentialStore: AuthTestCredentialStore(),
            defaults: defaults
        )
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        // Exercise the sidebar's sheet without an inherited AppServices.
        let state = Presentation()
        let host = UIHostingController(rootView: Color.clear.settingsSheet(
            isPresented: Bindable(state).isPresented, services: services,
            initialDestination: .switchAccount, onDismiss: { state.dismissed = true }
        ))
        window.rootViewController = host
        window.isHidden = false
        host.view.layoutIfNeeded()
        state.isPresented = true
        try await waitForPresentation { host.presentedViewController?.viewIfLoaded?.window != nil }
        let sheet = try #require(host.presentedViewController)
        sheet.view.layoutIfNeeded()
        state.isPresented = false
        try await waitForPresentation { state.dismissed }
    }

    @Observable fileprivate final class Presentation {
        var isPresented = false
        var dismissed = false
    }

    private func waitForPresentation(_ ready: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !ready() && ContinuousClock.now < deadline { await Task.yield() }
        try #require(ready())
    }
}
