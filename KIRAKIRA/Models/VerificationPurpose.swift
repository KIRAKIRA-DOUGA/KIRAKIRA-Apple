enum VerificationPurpose: String {
    case login
    case registration

    var mailTemplate: String {
        switch self {
        case .login: "SendLoginVerificationCode"
        case .registration: "SendRegistrationVerificationCode"
        }
    }
}
