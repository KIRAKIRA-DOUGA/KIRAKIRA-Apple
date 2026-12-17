import AVKit
import SwiftUI

struct SettingsSearchEntry: Identifiable {
    let id: SettingsPath
    let title: LocalizedStringResource
    let symbol: String
    let terms: [LocalizedStringResource]

    init(
        _ id: SettingsPath, _ title: LocalizedStringResource, _ symbol: String, _ terms: [LocalizedStringResource] = []
    ) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.terms = terms
    }

    static func matches(_ query: String, signedIn: Bool) -> [Self] {
        var entries: [Self] = []
        if signedIn {
            entries += [
                Self(
                    .profile, .settingsProfile, "person.crop.circle",
                    [
                        .profileAvatar, .settingsProfileUsername, .settingsProfileNickname, .settingsProfileBio,
                        .settingsProfileBirthday, .profileGender, .profileLabels,
                    ]),
                Self(
                    .privacy, .settingsPrivacy, "hand.raised",
                    [
                        .settingsProfileBirthday, .privacyAge, .privacyFollowing, .privacyFollowers, .userCollections,
                    ]),
                Self(
                    .security, .security, "lock",
                    [.securityChangeEmail, .securityChangePassword, .twoFactorAuthentication, .authenticator]),
                Self(.blocking, .settingsBlockAndHide, "nosign"),
                Self(.invitations, .invitationCode, "gift"),
            ]
            entries += BlockingRuleCategory.allCases.map { Self(.blockingRules($0), $0.title, $0.systemImage) }
        }
        entries += [
            Self(
                .appearance, .settingsAppearance, "circle.lefthalf.filled",
                [
                    .settingsAppearanceColorScheme, .settingsAppearanceColorSchemeAuto,
                    .settingsAppearanceColorSchemeDark,
                    .settingsAppearanceColorSchemeLight, .settingsAppearanceVideoDisplayStyle,
                ]),
            Self(
                .player, .settingsPlaying, "play.rectangle",
                AVPictureInPictureController.isPictureInPictureSupported()
                    ? [.settingsPlayingAutoPlay, .playbackPip, .settingsPlayingAutoPip, .playbackMini]
                    : [.settingsPlayingAutoPlay, .playbackPip, .playbackMini]),
            Self(
                .danmaku, .settingsDanmaku, "text.bubble",
                [
                    .danmakuVisible, .settingsDanmakuSize, .settingsDanmakuOpacity, .settingsDanmakuSpeed,
                    .danmakuRegion,
                    .danmakuScroll, .danmakuTop, .danmakuBottom, .danmakuReverse,
                ]),
            Self(.about, .settingsAbout, "info.circle"),
            Self(.switchAccount, .switchAccount, "person.2", [.guest, .addAccount, .accountRemove]),
        ]
        return entries.filter { entry in
            ([entry.title] + entry.terms).contains { String(localized: $0).localizedStandardContains(query) }
        }
    }
}

struct SettingsSearchResults: View {
    let query: String
    let signedIn: Bool

    var body: some View {
        let entries = SettingsSearchEntry.matches(query, signedIn: signedIn)
        Section {
            ForEach(entries) { entry in
                NavigationLink(value: entry.id) {
                    Label {
                        VStack(alignment: .leading) {
                            Text(entry.title)
                            if let detail = entry.terms.first(where: {
                                String(localized: $0).localizedStandardContains(query)
                            }) {
                                Text(detail).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    } icon: {
                        Image(systemName: entry.symbol)
                    }
                }
            }
            if entries.isEmpty { ContentUnavailableView.search(text: query).listRowBackground(Color.clear) }
        }
    }
}
