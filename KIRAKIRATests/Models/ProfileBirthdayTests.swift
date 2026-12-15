import Foundation
import Testing

@testable import KIRAKIRA

struct ProfileBirthdayTests {
    @Test func calendarSwitchKeepsTheSameDay() throws {
        var birthday = try #require(ProfileBirthday("2000-02-05"))
        let original = birthday.date
        birthday.calendar = .chinese
        #expect(birthday.date == original)
        #expect(birthday.encoded(preserving: "2000-02-05") == "2000-02-05[u-ca=chinese]")
        birthday.calendar = .gregorian
        #expect(birthday.encoded(preserving: "2000-02-05[u-ca=chinese]") == "2000-02-05")
    }

    @Test(arguments: ["2000-02-29[u-ca=gregory]", "2023-03-22[!u-ca=chinese]", "1870-01-01"])
    func unchangedBirthdayKeepsOriginalAnnotation(_ raw: String) throws {
        let birthday = try #require(ProfileBirthday(raw))
        #expect(ProfileBirthday.range.contains(birthday.date))
        #expect(birthday.encoded(preserving: raw) == raw)
        #expect(birthday.calendar == (raw.contains("chinese") ? .chinese : .gregorian))
    }

    @Test func emptyOrInvalidDatesAreNotToday() {
        #expect(ProfileBirthday("") == nil)
        #expect(ProfileBirthday("2025-02-29") == nil)
        #expect(ProfileBirthday("invalid") == nil)
    }
}
