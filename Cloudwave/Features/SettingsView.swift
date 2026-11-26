import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var auth: AuthManager
    @EnvironmentObject private var api: SoundCloudAPI

    @State private var clientID = ""
    @State private var clientSecret = ""
    @State private var isSecretVisible = false
    @State private var savedConfirmation = false

    var body: some View {
        NavigationStack {
            Form {
                accountSection
                credentialsSection
                playbackSection
                aboutSection
            }
            .navigationTitle("Einstellungen")
            .onAppear(perform: loadFields)
            .alert("Zugangsdaten gespeichert", isPresented: $savedConfirmation) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Client-ID und Secret liegen jetzt im iOS-Schlüsselbund dieses Geräts.")
            }
        }
    }

    // MARK: - Sections

    private var accountSection: some View {
        Section {
            if auth.isSignedIn {
                LabeledContent("Status", value: "Angemeldet")
                Button("Abmelden", role: .destructive) {
                    Task { await auth.signOut(api: api) }
                }
            } else {
                LabeledContent("Status", value: "Nicht angemeldet")
                Button {
                    Task { await auth.signIn() }
                } label: {
                    Label("Mit SoundCloud anmelden", systemImage: "person.badge.key")
                }
                .disabled(!auth.hasCredentials || auth.isAuthenticating)
            }

            if let error = auth.lastError {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        } header: {
            Text("Konto")
        } footer: {
            Text("Cloudwave spielt nur Inhalte ab, für die dein SoundCloud-Konto die Berechtigung hat. Premium-, Sperr- und Länderbeschränkungen von SoundCloud werden nicht umgangen.")
        }
    }

    private var credentialsSection: some View {
        Section {
            TextField("Client-ID", text: $clientID)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.callout.monospaced())

            HStack {
                Group {
                    if isSecretVisible {
                        TextField("Client-Secret", text: $clientSecret)
                    } else {
                        SecureField("Client-Secret", text: $clientSecret)
                    }
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.callout.monospaced())

                Button {
                    isSecretVisible.toggle()
                } label: {
                    Image(systemName: isSecretVisible ? "eye.slash" : "eye")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            Button("Zugangsdaten speichern") {
                auth.saveCredentials(clientID: clientID, clientSecret: clientSecret)
                savedConfirmation = true
            }
            .disabled(clientID.isEmpty || clientSecret.isEmpty)

            if auth.hasCredentials {
                Button("Zugangsdaten löschen", role: .destructive) {
                    auth.clearCredentials()
                    clientID = ""
                    clientSecret = ""
                }
            }
        } header: {
            Text("SoundCloud-API-Zugang")
        } footer: {
            Text("""
            Du brauchst eine eigene SoundCloud-Anwendung. SoundCloud vergibt Client-ID und \
            Client-Secret derzeit nur an Artist-Pro-Abonnenten über soundcloud.com/you/apps.

            Hinterlege bei der Registrierung exakt diese Redirect-URI:
            \(AppConfig.redirectURI)

            Das Secret wird ausschließlich im Schlüsselbund dieses Geräts gespeichert und ist \
            nicht Teil des Quellcodes oder der IPA.
            """)
        }
    }

    private var playbackSection: some View {
        Section {
            LabeledContent("Hintergrundwiedergabe", value: "aktiv")
            LabeledContent("Sperrbildschirm-Steuerung", value: "aktiv")
            LabeledContent("Werbung", value: "keine")
        } header: {
            Text("Wiedergabe")
        } footer: {
            Text("Die App enthält keinerlei Werbe-SDKs oder Tracking. Wiedergabe läuft über die offizielle SoundCloud-API.")
        }
    }

    private var aboutSection: some View {
        Section {
            LabeledContent("Version", value: "\(AppConfig.version) (\(AppConfig.build))")
            LabeledContent("Bundle-ID", value: Bundle.main.bundleIdentifier ?? "—")
        } header: {
            Text("Über Cloudwave")
        } footer: {
            Text("Inoffizieller, werbefreier Client. Nicht mit SoundCloud verbunden oder von SoundCloud unterstützt. Alle Inhalte und Marken gehören ihren jeweiligen Rechteinhabern.")
        }
    }

    private func loadFields() {
        clientID = auth.credentials?.clientID ?? ""
        clientSecret = auth.credentials?.clientSecret ?? ""
    }
}
