import Foundation

enum AuthError: LocalizedError {
    case missingCredentials
    case invalidAuthorizeURL
    case cancelled
    case sessionCouldNotStart
    case invalidCallback
    case stateMismatch
    case missingCode
    case server(String)
    case tokenExchangeFailed(String?)
    case notSignedIn

    var errorDescription: String? {
        switch self {
        case .missingCredentials:
            return "Client-ID und Client-Secret fehlen. Bitte in den Einstellungen eintragen."
        case .invalidAuthorizeURL:
            return "Die Authorisierungs-URL konnte nicht erzeugt werden."
        case .cancelled:
            return "Anmeldung abgebrochen."
        case .sessionCouldNotStart:
            return "Der Anmelde-Dialog konnte nicht geöffnet werden."
        case .invalidCallback:
            return "SoundCloud hat keine gültige Antwort zurückgegeben."
        case .stateMismatch:
            return "Sicherheitsprüfung fehlgeschlagen (state stimmt nicht überein)."
        case .missingCode:
            return "Der Autorisierungscode fehlt in der Antwort."
        case .server(let message):
            return "SoundCloud meldet: \(message)"
        case .tokenExchangeFailed(let body):
            if let body, !body.isEmpty {
                return "Token-Austausch fehlgeschlagen: \(body)"
            }
            return "Token-Austausch fehlgeschlagen."
        case .notSignedIn:
            return "Nicht bei SoundCloud angemeldet."
        }
    }
}

extension JSONDecoder {
    /// SoundCloud speaks snake_case throughout.
    static var soundcloud: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }
}
