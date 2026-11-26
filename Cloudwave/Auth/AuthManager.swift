import AuthenticationServices
import Foundation
import UIKit

/// Performs the documented SoundCloud OAuth 2.1 authorisation-code flow with
/// PKCE, keeps tokens in the Keychain and refreshes them on demand.
///
/// Note on the client secret: SoundCloud currently treats every registered
/// application as a *confidential* client, so `client_secret` is required for
/// the code and refresh exchanges. The user enters their own secret; it is
/// stored only in this device's Keychain and is never compiled into the app.
@MainActor
final class AuthManager: NSObject, ObservableObject {

    struct Credentials: Equatable {
        var clientID: String
        var clientSecret: String

        var isComplete: Bool {
            !clientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !clientSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    struct Session: Codable, Equatable {
        var accessToken: String
        var refreshToken: String
        var expiresAt: Date
    }

    private enum Key {
        static let clientID = "soundcloud.client_id"
        static let clientSecret = "soundcloud.client_secret"
        static let session = "soundcloud.session"
    }

    private struct TokenResponse: Decodable {
        let accessToken: String
        let refreshToken: String?
        let expiresIn: Int?
    }

    @Published private(set) var credentials: Credentials?
    @Published private(set) var session: Session?
    @Published private(set) var isAuthenticating = false
    @Published var lastError: String?

    private var webSession: ASWebAuthenticationSession?
    private var refreshTask: Task<String, Error>?

    var isSignedIn: Bool { session != nil }
    var hasCredentials: Bool { credentials?.isComplete == true }

    override init() {
        super.init()
        loadPersistedState()
    }

    // MARK: - Credentials

    func saveCredentials(clientID: String, clientSecret: String) {
        let trimmedID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSecret = clientSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        let newValue = Credentials(clientID: trimmedID, clientSecret: trimmedSecret)

        guard newValue != credentials else { return }

        Keychain.set(trimmedID, for: Key.clientID)
        Keychain.set(trimmedSecret, for: Key.clientSecret)
        credentials = newValue

        // Different app credentials invalidate the existing token pair.
        if session != nil {
            clearSession()
        }
    }

    func clearCredentials() {
        Keychain.remove(Key.clientID)
        Keychain.remove(Key.clientSecret)
        credentials = nil
        clearSession()
    }

    // MARK: - Sign in

    func signIn() async {
        guard let credentials, credentials.isComplete else {
            lastError = AuthError.missingCredentials.errorDescription
            return
        }
        guard !isAuthenticating else { return }

        isAuthenticating = true
        lastError = nil
        defer { isAuthenticating = false }

        let verifier = PKCE.randomVerifier()
        let state = PKCE.randomState()

        var components = URLComponents(
            url: AppConfig.authBase.appendingPathComponent("authorize"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [
            URLQueryItem(name: "client_id", value: credentials.clientID),
            URLQueryItem(name: "redirect_uri", value: AppConfig.redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "code_challenge", value: PKCE.challenge(for: verifier)),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "display", value: "popup")
        ]

        guard let authorizeURL = components?.url else {
            lastError = AuthError.invalidAuthorizeURL.errorDescription
            return
        }

        do {
            let callbackURL = try await presentWebAuthentication(authorizeURL)
            let items = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?.queryItems ?? []

            if let errorValue = items.first(where: { $0.name == "error" })?.value {
                throw AuthError.server(errorValue)
            }
            guard let returnedState = items.first(where: { $0.name == "state" })?.value,
                  returnedState == state else {
                throw AuthError.stateMismatch
            }
            guard let code = items.first(where: { $0.name == "code" })?.value else {
                throw AuthError.missingCode
            }

            let token = try await exchangeAuthorizationCode(
                code,
                verifier: verifier,
                credentials: credentials
            )
            apply(token)
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            // User dismissed the sheet: not an error worth surfacing loudly.
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func presentWebAuthentication(_ url: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            var hasResumed = false

            let session = ASWebAuthenticationSession(
                url: url,
                callbackURLScheme: AppConfig.callbackScheme
            ) { callbackURL, error in
                guard !hasResumed else { return }
                hasResumed = true
                if let error {
                    continuation.resume(throwing: error)
                } else if let callbackURL {
                    continuation.resume(returning: callbackURL)
                } else {
                    continuation.resume(throwing: AuthError.invalidCallback)
                }
            }

            session.presentationContextProvider = self
            // Reuse an existing SoundCloud browser session when possible.
            session.prefersEphemeralWebBrowserSession = false

            self.webSession = session

            if !session.start() {
                hasResumed = true
                continuation.resume(throwing: AuthError.sessionCouldNotStart)
            }
        }
    }

    // MARK: - Token exchange

    private func exchangeAuthorizationCode(
        _ code: String,
        verifier: String,
        credentials: Credentials
    ) async throws -> TokenResponse {
        var form = URLComponents()
        form.queryItems = [
            URLQueryItem(name: "grant_type", value: "authorization_code"),
            URLQueryItem(name: "client_id", value: credentials.clientID),
            URLQueryItem(name: "client_secret", value: credentials.clientSecret),
            URLQueryItem(name: "redirect_uri", value: AppConfig.redirectURI),
            URLQueryItem(name: "code_verifier", value: verifier),
            URLQueryItem(name: "code", value: code)
        ]
        return try await postTokenRequest(form)
    }

    private func postTokenRequest(_ form: URLComponents) async throws -> TokenResponse {
        var request = URLRequest(url: AppConfig.authBase.appendingPathComponent("oauth/token"))
        request.httpMethod = "POST"
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "accept")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = form.percentEncodedQuery?.data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8)
            throw AuthError.tokenExchangeFailed(body)
        }

        do {
            return try JSONDecoder.soundcloud.decode(TokenResponse.self, from: data)
        } catch {
            throw AuthError.tokenExchangeFailed(String(describing: error))
        }
    }

    private func apply(_ token: TokenResponse) {
        guard let refreshToken = token.refreshToken else {
            lastError = "SoundCloud hat kein Refresh-Token geliefert."
            return
        }
        let newSession = Session(
            accessToken: token.accessToken,
            refreshToken: refreshToken,
            expiresAt: Date().addingTimeInterval(TimeInterval(token.expiresIn ?? 3600))
        )
        session = newSession
        persist(newSession)
    }

    // MARK: - Token access

    /// Returns a usable access token, refreshing it if it is about to expire.
    /// Refresh tokens are single-use, so refreshes are serialised through one
    /// in-flight task and the new pair is persisted immediately.
    func validAccessToken() async throws -> String {
        guard let session else { throw AuthError.notSignedIn }

        if session.expiresAt.timeIntervalSinceNow > 60 {
            return session.accessToken
        }
        if let refreshTask {
            return try await refreshTask.value
        }

        let task = Task<String, Error> { [weak self] in
            guard let self else { throw AuthError.notSignedIn }
            return try await self.refresh(using: session)
        }
        refreshTask = task

        defer { refreshTask = nil }
        return try await task.value
    }

    private func refresh(using session: Session) async throws -> String {
        guard let credentials, credentials.isComplete else {
            clearSession()
            throw AuthError.missingCredentials
        }

        var form = URLComponents()
        form.queryItems = [
            URLQueryItem(name: "grant_type", value: "refresh_token"),
            URLQueryItem(name: "client_id", value: credentials.clientID),
            URLQueryItem(name: "client_secret", value: credentials.clientSecret),
            URLQueryItem(name: "refresh_token", value: session.refreshToken)
        ]

        do {
            let token = try await postTokenRequest(form)
            apply(token)
            guard let newSession = self.session else { throw AuthError.tokenExchangeFailed(nil) }
            return newSession.accessToken
        } catch {
            // A failed refresh cannot be recovered without a new sign-in.
            clearSession()
            throw error
        }
    }

    // MARK: - Sign out

    /// Revokes the token pair server-side, then clears local state.
    func signOut(api: SoundCloudAPI?) async {
        if let api {
            await api.disconnect()
        }
        clearSession()
    }

    func clearSession() {
        Keychain.remove(Key.session)
        session = nil
    }

    // MARK: - Persistence

    private func loadPersistedState() {
        let id = Keychain.value(for: Key.clientID) ?? ""
        let secret = Keychain.value(for: Key.clientSecret) ?? ""
        if !id.isEmpty || !secret.isEmpty {
            credentials = Credentials(clientID: id, clientSecret: secret)
        }

        if let json = Keychain.value(for: Key.session),
           let data = json.data(using: .utf8),
           let stored = try? JSONDecoder().decode(Session.self, from: data) {
            session = stored
        }
    }

    private func persist(_ session: Session) {
        guard let data = try? JSONEncoder().encode(session),
              let json = String(data: data, encoding: .utf8) else { return }
        Keychain.set(json, for: Key.session)
    }
}

// MARK: - ASWebAuthenticationPresentationContextProviding

extension AuthManager: ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes
            .flatMap { $0.windows }
            .first(where: { $0.isKeyWindow })
        return window ?? ASPresentationAnchor()
    }
}
