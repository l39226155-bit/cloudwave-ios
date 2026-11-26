import Foundation

enum APIError: LocalizedError {
    case invalidURL
    case notSignedIn
    case http(status: Int, message: String?)
    case decoding(String)
    case transport(String)
    case noStream

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Ungültige Anfrage an SoundCloud."
        case .notSignedIn:
            return "Nicht bei SoundCloud angemeldet."
        case let .http(status, message):
            if let message, !message.isEmpty {
                return "SoundCloud-Fehler \(status): \(message)"
            }
            return "SoundCloud-Fehler \(status)."
        case .decoding(let detail):
            return "Antwort von SoundCloud konnte nicht gelesen werden: \(detail)"
        case .transport(let detail):
            return "Netzwerkfehler: \(detail)"
        case .noStream:
            return "Für diesen Titel gibt es keinen Stream (eventuell eingeschränkt)."
        }
    }
}
