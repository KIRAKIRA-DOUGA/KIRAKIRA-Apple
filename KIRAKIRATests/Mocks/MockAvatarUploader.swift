import Foundation

@testable import KIRAKIRA

actor MockAvatarUploader: AvatarUploading {
    private(set) var calls = 0
    func upload(_ jpeg: Data, ticket: AvatarTicketDTO) async throws -> String {
        calls += 1
        guard ticket.success, let name = ticket.userAvatarFilename, !jpeg.isEmpty else {
            throw AccountSettingsError.invalid
        }
        return name
    }
}
