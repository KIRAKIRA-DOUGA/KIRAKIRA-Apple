import SwiftUI

public struct AppSettings {
    let videoDisplayStyle = AppStorage(wrappedValue: ViewStyle.card, "videoDisplayStyle")
    let isFirstLaunch = AppStorage(wrappedValue: true, "isFirstLaunch")
    let globalColorScheme = AppStorage(wrappedValue: GlobalColorScheme.auto, "globalColorScheme")
    let tabViewCustomization = AppStorage(wrappedValue: TabViewCustomization(), "tabViewCustomization")

    let autoplay = AppStorage(wrappedValue: false, "autoplay")
    let inAppMiniPlayer = AppStorage(wrappedValue: true, "inAppMiniPlayer")
    let automaticPiP = AppStorage(wrappedValue: true, "automaticPiP")
    let danmakuVisible = AppStorage(wrappedValue: true, "danmakuVisible")
    let danmakuOpacity = AppStorage(wrappedValue: 1.0, "danmakuOpacity")
    let danmakuScale = AppStorage(wrappedValue: 1.0, "danmakuScale")
    let danmakuSpeed = AppStorage(wrappedValue: 1.0, "danmakuSpeed")
    let danmakuRegion = AppStorage(wrappedValue: 100, "danmakuRegion")
    let danmakuRTL = AppStorage(wrappedValue: true, "danmakuRTL")
    let danmakuLTR = AppStorage(wrappedValue: true, "danmakuLTR")
    let danmakuTop = AppStorage(wrappedValue: true, "danmakuTop")
    let danmakuBottom = AppStorage(wrappedValue: true, "danmakuBottom")

    public static let shared = AppSettings()
}

/// A property wrapper that provides a binding to a value stored in `AppSettings`,
/// allowing views to read and write shared app configuration using a key path.
@propertyWrapper
public struct AppSetting<T>: DynamicProperty {
    @AppStorage private var value: T

    public init(_ keyPath: KeyPath<AppSettings, AppStorage<T>>, appSettings: AppSettings = .shared) {
        _value = appSettings[keyPath: keyPath]
    }

    public var wrappedValue: T {
        get { value }
        nonmutating set { value = newValue }
    }

    public var projectedValue: Binding<T> { $value }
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
