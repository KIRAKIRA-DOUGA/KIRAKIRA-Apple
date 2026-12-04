import Foundation

struct HistoryDaySection: Identifiable, Equatable {
    let date: Date
    let items: [BrowsingHistoryItem]

    var id: Date { date }

    static func sections(
        from items: [BrowsingHistoryItem],
        matching searchText: String,
        calendar: Calendar
    ) -> [HistoryDaySection] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        var itemsByDay: [Date: [BrowsingHistoryItem]] = [:]

        for item in items {
            if !query.isEmpty {
                let matchesTitle = item.title.localizedCaseInsensitiveContains(query)
                let matchesUploader = item.uploader?.localizedCaseInsensitiveContains(query) == true
                guard matchesTitle || matchesUploader else { continue }
            }

            let day = calendar.startOfDay(for: item.lastUpdateDateTime)
            itemsByDay[day, default: []].append(item)
        }

        return
            itemsByDay
            .map { HistoryDaySection(date: $0.key, items: $0.value) }
            .sorted { $0.date > $1.date }
    }
}
