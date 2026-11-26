import Foundation

/// Thin typed client over the documented SoundCloud API v2
/// (https://developers.soundcloud.com/docs/api/guide).
///
/// Every request is authorised with `Authorization: OAuth <access_token>`.
@MainActor
final class SoundCloudAPI: ObservableObject {
    private let auth: AuthManager
    private let session: URLSession

    init(auth: AuthManager) {
        self.auth = auth
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 25
        configuration.timeoutIntervalForResource = 60
        configuration.waitsForConnectivity = true
        configuration.httpAdditionalHeaders = ["accept": "application/json; charset=utf-8"]
        self.session = URLSession(configuration: configuration)
    }

    // MARK: - Library

    func currentUser() async throws -> SCUser {
        try await get(path: "me")
    }

    func likedTracks(next: String? = nil) async throws -> Page<SCTrack> {
        if let next {
            return try await get(urlString: next)
        }
        return try await get(
            path: "me/likes/tracks",
            query: [
                URLQueryItem(name: "limit", value: "\(AppConfig.pageSize)"),
                URLQueryItem(name: "linked_partitioning", value: "true")
            ]
        )
    }

    func uploadedTracks(next: String? = nil) async throws -> Page<SCTrack> {
        if let next {
            return try await get(urlString: next)
        }
        return try await get(
            path: "me/tracks",
            query: [
                URLQueryItem(name: "limit", value: "\(AppConfig.pageSize)"),
                URLQueryItem(name: "linked_partitioning", value: "true")
            ]
        )
    }

    func playlists(next: String? = nil) async throws -> Page<SCPlaylist> {
        if let next {
            return try await get(urlString: next)
        }
        return try await get(
            path: "me/playlists",
            query: [
                URLQueryItem(name: "limit", value: "\(AppConfig.pageSize)"),
                URLQueryItem(name: "linked_partitioning", value: "true")
            ]
        )
    }

    func playlist(id: Int) async throws -> SCPlaylist {
        try await get(path: "playlists/\(id)", query: [URLQueryItem(name: "show_tracks", value: "true")])
    }

    // MARK: - Search

    func searchTracks(_ query: String, next: String? = nil) async throws -> Page<SCTrack> {
        if let next {
            return try await get(urlString: next)
        }
        return try await get(
            path: "tracks",
            query: [
                URLQueryItem(name: "q", value: query),
                URLQueryItem(name: "access", value: "playable"),
                URLQueryItem(name: "limit", value: "\(AppConfig.pageSize)"),
                URLQueryItem(name: "linked_partitioning", value: "true")
            ]
        )
    }

    func resolve(permalink: String) async throws -> SCPlaylist? {
        // `/resolve` returns either a track or a playlist; only playlists are
        // handled here, tracks are resolved through search instead.
        let url = try makeURL(path: "resolve", query: [URLQueryItem(name: "url", value: permalink)])
        let data = try await perform(url: url)
        return try? JSONDecoder.soundcloud.decode(SCPlaylist.self, from: data)
    }

    // MARK: - Playback

    /// Authorisation header value for AVFoundation stream requests.
    func streamAuthorization() async throws -> String {
        let token = try await auth.validAccessToken()
        return "OAuth \(token)"
    }

    /// Resolves a directly playable stream URL plus its MIME type.
    func streamURL(for track: SCTrack) async throws -> (url: URL, mimeType: String?) {
        guard track.isPlayable else { throw APIError.noStream }

        let response: StreamsResponse = try await get(path: "tracks/\(track.id)/streams")
        let candidates = response.transcodings
            .filter { !($0.snipped ?? false) }
            .sorted { $0.sortKey < $1.sortKey }

        guard let chosen = candidates.first, let url = URL(string: chosen.url) else {
            throw APIError.noStream
        }
        return (url, chosen.format?.mimeType)
    }

    /// Revokes this app's OAuth access for the current user.
    func disconnect() async {
        guard let token = try? await auth.validAccessToken(),
              let url = try? makeURL(path: "disconnect", query: []) else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("OAuth \(token)", forHTTPHeaderField: "Authorization")
        _ = try? await session.data(for: request)
    }

    // MARK: - Transport

    private func makeURL(path: String, query: [URLQueryItem]) throws -> URL {
        guard var components = URLComponents(
            url: AppConfig.apiBase.appendingPathComponent(path),
            resolvingAgainstBaseURL: false
        ) else {
            throw APIError.invalidURL
        }
        if !query.isEmpty {
            components.queryItems = query
        }
        guard let url = components.url else { throw APIError.invalidURL }
        return url
    }

    private func get<T: Decodable>(path: String, query: [URLQueryItem] = []) async throws -> T {
        let url = try makeURL(path: path, query: query)
        let data = try await perform(url: url)
        do {
            return try JSONDecoder.soundcloud.decode(T.self, from: data)
        } catch {
            throw APIError.decoding(String(describing: error))
        }
    }

    private func get<T: Decodable>(urlString: String) async throws -> T {
        guard let url = URL(string: urlString) else { throw APIError.invalidURL }
        let data = try await perform(url: url)
        do {
            return try JSONDecoder.soundcloud.decode(T.self, from: data)
        } catch {
            throw APIError.decoding(String(describing: error))
        }
    }

    private func perform(url: URL) async throws -> Data {
        let token = try await auth.validAccessToken()

        var request = URLRequest(url: url)
        request.setValue("OAuth \(token)", forHTTPHeaderField: "Authorization")

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw APIError.transport("Keine HTTP-Antwort erhalten.")
            }
            guard (200..<300).contains(http.statusCode) else {
                throw APIError.http(status: http.statusCode, message: Self.message(from: data))
            }
            return data
        } catch let error as APIError {
            throw error
        } catch let error as AuthError {
            throw error
        } catch {
            throw APIError.transport(error.localizedDescription)
        }
    }

    /// SoundCloud error bodies look like `{"code":401,"message":"..."}`.
    private static func message(from data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return object["message"] as? String ?? object["error"] as? String
    }
}
