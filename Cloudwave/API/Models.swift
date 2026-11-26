import Foundation

struct SCUser: Codable, Identifiable, Hashable {
    let id: Int
    var username: String
    var fullName: String?
    var permalinkUrl: String?
    var avatarUrl: String?
}

struct SCTrack: Codable, Identifiable, Hashable {
    let id: Int
    var title: String
    /// Milliseconds.
    var duration: Int?
    /// Milliseconds; includes the full track where `duration` is capped.
    var fullDuration: Int?
    var permalinkUrl: String?
    var artworkUrl: String?
    var streamable: Bool?
    var access: String?
    var genre: String?
    var playbackCount: Int?
    var user: SCUser?

    var displayDuration: TimeInterval {
        TimeInterval(fullDuration ?? duration ?? 0) / 1000
    }

    /// SoundCloud marks tracks that may not be streamed off-platform as
    /// `blocked` (paywalled, geo-restricted or creator-restricted).
    var isPlayable: Bool {
        (access ?? "playable") != "blocked" && (streamable ?? true)
    }

    /// SoundCloud serves 100x100 artwork by default; the bigger renditions use
    /// the same path with a different suffix.
    func artworkURL(size: Int = 500) -> URL? {
        guard var value = artworkUrl, !value.isEmpty else { return nil }
        value = value.replacingOccurrences(of: "-large.", with: "-t\(size)x\(size).")
        if !value.contains("-t\(size)x\(size)") {
            value = value.replacingOccurrences(of: "-tiny.", with: "-t\(size)x\(size).")
        }
        return URL(string: value)
    }
}

struct SCPlaylist: Codable, Identifiable, Hashable {
    let id: Int
    var title: String
    var artworkUrl: String?
    var trackCount: Int?
    var duration: Int?
    var permalinkUrl: String?
    var user: SCUser?
    /// Optional because playlist payloads can contain `null` placeholders for
    /// tracks that were deleted or made private.
    var tracks: [SCTrack?]?

    var playableTracks: [SCTrack] {
        (tracks ?? []).compactMap { $0 }.filter { $0.isPlayable }
    }

    func artworkURL(size: Int = 500) -> URL? {
        guard var value = artworkUrl, !value.isEmpty else { return nil }
        value = value.replacingOccurrences(of: "-large.", with: "-t\(size)x\(size).")
        return URL(string: value)
    }
}

/// Cursor-based page returned by `linked_partitioning=1` endpoints.
struct Page<T: Decodable>: Decodable {
    let collection: [T]
    let nextHref: String?
}

struct Transcoding: Decodable, Hashable {
    struct Format: Decodable, Hashable {
        /// `protocol` is a Swift keyword, so it needs an explicit mapping.
        let protocolName: String?
        let mimeType: String?

        enum CodingKeys: String, CodingKey {
            case protocolName = "protocol"
            case mimeType
        }
    }

    let url: String
    let preset: String?
    let snipped: Bool?
    let format: Format?

    /// Progressive (plain HTTP) streams are preferred because AVPlayer can
    /// forward arbitrary requests for them through our resource loader. HLS
    /// manifolds contain absolute child URLs that would bypass the loader.
    var isProgressive: Bool {
        (format?.protocolName ?? "") == "progressive"
    }

    var sortKey: Int {
        if isProgressive {
            return (format?.mimeType ?? "").contains("mpeg") ? 0 : 1
        }
        return 2
    }
}

struct StreamsResponse: Decodable {
    let transcodings: [Transcoding]
}
