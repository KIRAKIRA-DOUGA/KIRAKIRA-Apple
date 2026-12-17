import AVKit
import SwiftUI

struct SettingsPlayerView: View {
    var title: LocalizedStringResource = .settingsPlaying
    @AppSetting(\.autoplay) private var autoplay
    @AppSetting(\.inAppMiniPlayer) private var mini
    @AppSetting(\.automaticPiP) private var pip

    var body: some View {
        List {
            Section {
                Toggle(isOn: $autoplay) {
                    Label(.settingsPlayingAutoPlay, systemImage: "autostartstop")
                }
            }
            Section {
                Toggle(isOn: $mini) { Label(.playbackMini, systemImage: "pip.enter") }
                if AVPictureInPictureController.isPictureInPictureSupported() {
                    Toggle(isOn: $pip) { Label(.settingsPlayingAutoPip, systemImage: "pip") }
                }
            } header: {
                Text(.playbackPip)
            }
        }
        .tint(.accent)
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .navigationTitle(title)
    }
}

#Preview { SettingsPlayerView() }
