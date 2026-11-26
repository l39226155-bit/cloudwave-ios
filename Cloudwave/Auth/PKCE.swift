import Foundation
import CryptoKit

/// RFC 7636 Proof Key for Code Exchange helpers.
enum PKCE {
    /// A high-entropy code verifier: 32 random bytes, base64url encoded
    /// (43 characters, inside the 43...128 range the RFC allows).
    static func randomVerifier() -> String {
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<32).map { _ in UInt8.random(in: 0...255, using: &generator) }
        return Data(bytes).base64URLEncodedString()
    }

    /// A short random nonce for the OAuth `state` parameter (CSRF protection).
    static func randomState() -> String {
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<16).map { _ in UInt8.random(in: 0...255, using: &generator) }
        return Data(bytes).base64URLEncodedString()
    }

    /// S256 challenge: BASE64URL(SHA256(ASCII(verifier))).
    static func challenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Data(digest).base64URLEncodedString()
    }
}

extension Data {
    func base64URLEncodedString() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
