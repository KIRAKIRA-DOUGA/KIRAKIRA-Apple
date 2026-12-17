import Foundation

nonisolated struct ProfileLabel: Codable, Equatable, Identifiable, Sendable {
    let id: Int
    let labelName: String
}

nonisolated struct ProfileDraft: Encodable, Equatable, Sendable {
    var username: String
    var userNickname: String
    var signature: String
    var avatar: String
    var userBannerImage: String
    var gender: String
    var userBirthday: String
    var label: [ProfileLabel]

    init(_ profile: AccountProfileDTO) {
        username = profile.username ?? ""
        userNickname = profile.userNickname ?? ""
        signature = profile.signature ?? ""
        avatar = profile.avatar ?? ""
        userBannerImage = profile.userBannerImage ?? ""
        gender = profile.gender ?? ""
        userBirthday = profile.userBirthday ?? ""
        label = profile.label ?? []
    }

    var validNames: Bool {
        [username, userNickname].allSatisfy {
            !$0.isEmpty && $0.utf16.count <= 20 && !$0.contains("  ")
                && $0 == $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    mutating func addTag(_ input: String) {
        let name = input.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
        guard !name.isEmpty, !label.contains(where: { $0.labelName == name }) else { return }
        let ids = Set(label.map(\.id))
        var id = 0
        while ids.contains(id) { id += 1 }
        label.append(ProfileLabel(id: id, labelName: name))
    }
}

nonisolated struct ProfileBirthday: Equatable, Sendable {
    var date: Date
    var calendar: Calendar.Identifier

    // The wire date is always Gregorian. The annotation only changes its presentation.
    private static var format: Date.ISO8601FormatStyle {
        Date.ISO8601FormatStyle(timeZone: .current).year().month().day()
    }

    static var range: ClosedRange<Date> {
        let start = Calendar(identifier: .gregorian).date(from: DateComponents(year: 1870, month: 1, day: 1))!
        return start ... .now
    }

    init(date: Date = .now, calendar: Calendar.Identifier = .gregorian) {
        self.date = date
        self.calendar = calendar
    }

    init?(_ value: String) {
        let day = String(value.prefix(10))
        guard let date = try? Self.format.parse(day), Self.format.format(date) == day else { return nil }
        self.date = date
        calendar = value.localizedCaseInsensitiveContains("u-ca=chinese") ? .chinese : .gregorian
    }

    func encoded(preserving original: String) -> String {
        if let previous = Self(original), previous.calendar == calendar,
            Calendar(identifier: .gregorian).isDate(previous.date, inSameDayAs: date)
        {
            return original
        }
        return Self.format.format(date) + (calendar == .chinese ? "[u-ca=chinese]" : "")
    }
}

nonisolated struct AvatarTicketDTO: Decodable, Sendable {
    let success: Bool
    let userAvatarUploadSignedUrl: URL?
    let userAvatarFilename: String?
}

nonisolated struct AccountMutationDTO: Decodable, Sendable {
    let success: Bool
    let isExists: Bool?
    let isCoolingDown: Bool?
    let isMaxDailyCreateAttempts: Bool?
    let isMaxDailyVerifierAttempts: Bool?
}

nonisolated struct AuthenticatorSetupDTO: Decodable, Sendable {
    struct Setup: Decodable, Sendable {
        let otpAuth: String
        var secret: String? {
            guard let parts = URLComponents(string: otpAuth), parts.scheme == "otpauth", parts.host == "totp",
                let value = parts.queryItems?.first(where: { $0.name == "secret" })?.value,
                value.range(of: "^[A-Z2-7]+$", options: .regularExpression) != nil
            else { return nil }
            return value
        }
    }
    let success: Bool
    let isExists: Bool?
    let result: Setup?
}

nonisolated struct AuthenticatorCodesDTO: Decodable, Sendable {
    struct Codes: Decodable, Sendable {
        let backupCode: [String]
        let recoveryCode: String
        var valid: Bool {
            backupCode.count == 5 && Set(backupCode).count == 5 && backupCode.allSatisfy { Self.valid($0, length: 6) }
                && Self.valid(recoveryCode, length: 24)
        }
        private static func valid(_ code: String, length: Int) -> Bool {
            code.count == length && code.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
        }
    }
    let success: Bool
    let result: Codes?
    private enum CodingKeys: CodingKey { case success, result }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        success = try container.decode(Bool.self, forKey: .success)
        // Binding may have succeeded even if the one-time codes are unreadable.
        result = try? container.decode(Codes.self, forKey: .result)
    }
}
