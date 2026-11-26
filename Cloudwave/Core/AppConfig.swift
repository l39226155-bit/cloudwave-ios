import Foundation

/// Build-time and protocol constants. Nothing secret lives here: the OAuth
/// client credentials are entered by the user at runtime and stored in the
/// iOS Keychain.
enum AppConfig {
    static let appName = "Cloudwave"

    static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    static var build: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }

    /// SoundCloud API base (documented).
    static let apiBase = URL(string: "https://api.soundcloud.com")!

    /// SoundCloud authorisation server (documented).
    static let authBase = URL(string: "https://secure.soundcloud.com")!

    /// Must match the redirect URI registered for the user's SoundCloud app.
    static let redirectURI = "cloudwave://soundcloud/callback"

    /// Custom URL scheme declared in Info.plist; ASWebAuthenticationSession
    /// intercepts the redirect that carries the authorisation code.
    static let callbackScheme = "cloudwave"

    /// Custom scheme used to route AVFoundation asset requests through our
    /// resource loader so the OAuth header can be attached.
    static let streamScheme = "cloudwave-stream"

    static let pageSize = 50
}
