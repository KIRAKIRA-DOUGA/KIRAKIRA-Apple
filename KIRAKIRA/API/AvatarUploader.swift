import Foundation

nonisolated protocol AvatarUploading: Sendable {
    func upload(_ jpeg: Data, ticket: AvatarTicketDTO) async throws -> String
}

nonisolated final class AvatarUploader: NSObject, AvatarUploading, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) { completionHandler(nil) }

    func upload(_ jpeg: Data, ticket: AvatarTicketDTO) async throws -> String {
        guard ticket.success, let url = ticket.userAvatarUploadSignedUrl, url.scheme == "https",
            url.host == "upload.imagedelivery.net", (url.port ?? 443) == 443, url.user == nil, url.password == nil,
            let name = ticket.userAvatarFilename, name.range(of: "^[a-zA-Z0-9_-]+$", options: .regularExpression) != nil
        else { throw AccountSettingsError.invalid }
        let boundary = UUID().uuidString
        var body = Data(
            "--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"avatar.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n"
                .utf8)
        body.append(jpeg)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            let (data, response) = try await session.upload(for: request, from: body)
            guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode),
                try JSONDecoder().decode(AccountMutationDTO.self, from: data).success
            else { throw AccountSettingsError.rejected }
            return name
        } catch URLError.cancelled { throw CancellationError() } catch { throw AccountSettingsError.rejected }
    }
}
