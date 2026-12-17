import Foundation

nonisolated struct DanmakuResponseDTO: Decodable, Sendable {
    let danmaku: [DanmakuDTO]

    private enum CodingKeys: String, CodingKey {
        case success, danmaku
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard try container.decode(Bool.self, forKey: .success) else {
            throw DecodingError.dataCorruptedError(
                forKey: .success, in: container, debugDescription: "Danmaku request was rejected."
            )
        }
        // Rosales orders by edit date. Sort in the decoder, before returning to the main actor.
        var entries = try container.decodeIfPresent([DanmakuDTO].self, forKey: .danmaku) ?? []
        entries.removeAll { !$0.time.isFinite || $0.time < 0 }
        entries.sort { $0.time < $1.time }
        danmaku = entries
    }
}

nonisolated struct DanmakuDTO: Codable, Identifiable, Equatable, Sendable {
    let _id: String
    let text: String  // the danmaku content
    let color: String  // hex color code, e.g. "#FFFFFF"
    let fontSize: DanmakuFontSize
    let mode: DanmakuPosition
    let time: TimeInterval
    let enableRainbow: Bool?

    var id: String { _id }
}

nonisolated enum DanmakuPosition: String, Codable, Sendable, CaseIterable {
    case rtl
    case ltr
    case top
    case bottom
}

nonisolated enum DanmakuFontSize: String, Codable, Sendable {
    case small
    case medium
    case large
}
