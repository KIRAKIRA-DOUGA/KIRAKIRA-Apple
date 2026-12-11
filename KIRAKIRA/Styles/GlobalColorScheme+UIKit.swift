import UIKit

extension GlobalColorScheme {
    var uiColorScheme: UIUserInterfaceStyle {
        switch self {
        case .auto:
            return .unspecified
        case .light:
            return .light
        case .dark:
            return .dark
        }
    }
}
