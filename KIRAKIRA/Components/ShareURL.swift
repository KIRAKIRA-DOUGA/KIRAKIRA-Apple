import Foundation

/// Public web links shared to other apps; they match the Android client's links.
nonisolated enum ShareURL {
    static func profile(uid: Int) -> URL {
        URL(string: "https://kirakira.moe/user/\(uid)")!
    }

    static func video(id: Int) -> URL {
        URL(string: "https://kirakira.moe/video/kv\(id)")!
    }
}
