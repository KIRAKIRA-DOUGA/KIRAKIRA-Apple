import Combine
import SwiftUI

public class AppSettings: ObservableObject {
    @AppStorage("videoDisplayStyle") var videoDisplayStyle: ViewStyle = .card
    @AppStorage("isFirstLaunch") var isFirstLaunch: Bool = true
    @AppStorage("globalColorScheme") var globalColorScheme: GlobalColorScheme = .auto
    @AppStorage("tabViewCustomization") var tabViewCustomization = TabViewCustomization()

    @AppStorage("autoplay") var autoplay = false
    @AppStorage("inAppMiniPlayer") var inAppMiniPlayer = true
    @AppStorage("automaticPiP") var automaticPiP = true
    @AppStorage("danmakuVisible") var danmakuVisible = true
    @AppStorage("danmakuOpacity") var danmakuOpacity = 1.0
    @AppStorage("danmakuScale") var danmakuScale = 1.0
    @AppStorage("danmakuSpeed") var danmakuSpeed = 1.0
    @AppStorage("danmakuRegion") var danmakuRegion = 100
    @AppStorage("danmakuRTL") var danmakuRTL = true
    @AppStorage("danmakuLTR") var danmakuLTR = true
    @AppStorage("danmakuTop") var danmakuTop = true
    @AppStorage("danmakuBottom") var danmakuBottom = true

    public static let shared = AppSettings()
}

/// A property wrapper that provides a binding to a value stored in `AppSettings`,
/// allowing views to read and write shared app configuration using a key path.
@propertyWrapper
public struct AppSetting<T>: DynamicProperty {
    @ObservedObject private var appSettings: AppSettings
    private let keyPath: ReferenceWritableKeyPath<AppSettings, T>

    public init(_ keyPath: ReferenceWritableKeyPath<AppSettings, T>, appSettings: AppSettings = .shared) {
        self.keyPath = keyPath
        self.appSettings = appSettings
    }

    public var wrappedValue: T {
        get { appSettings[keyPath: keyPath] }
        nonmutating set { appSettings[keyPath: keyPath] = newValue }
    }

    public var projectedValue: Binding<T> {
        Binding(
            get: { appSettings[keyPath: keyPath] },
            set: { value in
                appSettings[keyPath: keyPath] = value
            }
        )
    }
}

enum ViewStyle: String, CaseIterable, Identifiable {
    case row
    case card
    case smallCard

    var id: String { rawValue }

    var displayName: LocalizedStringResource {
        switch self {
        case .row:
            return LocalizedStringResource.settingsVideoDisplayStyleRow
        case .card:
            return LocalizedStringResource.settingsVideoDisplayStyleCard
        case .smallCard:
            return LocalizedStringResource.settingsVideoDisplayStyleSmallCard
        }
    }
}

enum GlobalColorScheme: String, CaseIterable, Identifiable {
    case auto
    case light
    case dark

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .auto:
            return .none
        case .light:
            return .light
        case .dark:
            return .dark
        }
    }
}
