import SwiftUI

nonisolated struct SmartDateFormatStyle: FormatStyle {
    var absoluteThresholdInDays: Int = 7

    func format(_ value: Date) -> String {
        let calendar = Calendar.current
        let now = Date.now

        let startOfValue = calendar.startOfDay(for: value)
        let startOfToday = calendar.startOfDay(for: now)
        let dayOffset = calendar.dateComponents([.day], from: startOfToday, to: startOfValue).day ?? 0

        if abs(dayOffset) < absoluteThresholdInDays {
            let formatter = RelativeDateTimeFormatter()
            formatter.unitsStyle = .abbreviated
            formatter.dateTimeStyle = .named
            formatter.formattingContext = .standalone
            return formatter.localizedString(from: DateComponents(day: dayOffset))
        }

        let currentYear = calendar.component(.year, from: now)
        let dateYear = calendar.component(.year, from: value)

        if currentYear == dateYear {
            return value.formatted(.dateTime.month(.abbreviated).day())
        } else {
            return value.formatted(date: .abbreviated, time: .omitted)
        }
    }
}

extension FormatStyle where Self == SmartDateFormatStyle {
    static var smartDate: SmartDateFormatStyle {
        SmartDateFormatStyle()
    }

    static func smartDate(thresholdInDays: Int) -> SmartDateFormatStyle {
        SmartDateFormatStyle(absoluteThresholdInDays: thresholdInDays)
    }
}
