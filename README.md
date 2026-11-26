# Cloudwave — werbefreier SoundCloud-Client für iOS

Ein eigenständiger, inoffizieller iOS-Client für SoundCloud: SwiftUI, kein
Werbe-SDK, keine Tracker. Hintergrundwiedergabe und
Sperrbildschirm-Steuerung sind implementiert und kompilieren — auf einem
Gerät gestartet wurden sie nie (Abschnitt 0 und 6).
Geschrieben gegen die **offizielle SoundCloud-API** — es wird kein Proxy
verwendet, keine Premium-Prüfung umgangen und nichts entschlüsselt.

**Version:** `1.0.0` (siehe `VERSION`)
**Deployment-Target:** iOS 17.0 · vorgesehen für iPhone 11 (A13) und neuer
**Stand:** kompiliert (CI, macOS-15 / Xcode 16) — **nie gestartet, nie getestet**
**Bundle-ID:** `io.cloudwave.app`

---

## 0. Wichtig zuerst: was hier liegt und was nicht

In diesem Repository liegt **der vollständige Quellcode plus eine Build-Pipeline,
die eine unsignierte IPA erzeugt**. Die IPA ist **nicht eingecheckt**, sondern
hängt als Asset am Release **v1.0.0** — gebaut auf einem kostenlosen
GitHub-macOS-Runner, ohne Apple-Developer-Konto, ohne Zertifikat, ohne Mac.
iOS-Binärdateien lassen sich ausschließlich mit Apples SDK unter macOS
erzeugen; es gibt dafür keinen legalen Windows- oder Linux-Weg.

Der CI-Lauf vom 26.11.2026 war **erfolgreich**: Die App kompiliert mit Xcode 16,
die IPA enthält ein arm64-Binary (Bundle-ID `io.cloudwave.app`, Version 1.0.0).
**Gestartet wurde sie nie** — es gibt keinen Test auf einem Gerät und keinen
Test gegen die Live-API (Abschnitt 6).

---

## 1. SoundCloud-App und API: die rechtlichen und technischen Fakten

### 1.1 Die offizielle App

Die offizielle SoundCloud-iOS-App ist **Closed Source**. Es gibt keinen
Quellcode, kein Open-Source-Archiv und keine „Entwicklungsgrundlage", die
SoundCloud herausgibt. Wer eine IPA der Original-App herunterlädt oder mit
fremden Zertifikaten signiert, verstößt gegen die Nutzungsbedingungen und
verteilt fremdes, urheberrechtlich geschütztes Material — dieser Weg wurde
hier bewusst nicht verfolgt. Die exakte Versionsnummer der App Store-Version
steht im App-Store-Eintrag; sie ist für dieses Projekt irrelevant, weil
Cloudwave die App nicht modifiziert, sondern ein eigener Client ist.

### 1.2 Die API ist offen — mit einer Bedingung

Seit **18. Mai 2026** vergibt SoundCloud wieder API-Zugangsdaten, und zwar
sofort per Self-Service. Die Bedingung:

> Du brauchst ein **Artist-Pro-Abonnement**, um eine Anwendung zu registrieren
> und `client_id` / `client_secret` zu erhalten.
> — developers.soundcloud.com/docs/api/register-app

Registrierung: <https://soundcloud.com/you/apps>

### 1.3 Der Knackpunkt: kein „public client"

Die API-Doku sagt es ausdrücklich:

> „All clients are currently treated as **confidential rather than public**,
> meaning a secret is required to obtain a token."

Für den Code-Tausch **und** für jeden Token-Refresh wird also das
`client_secret` benötigt. In einer iOS-App gibt es keinen wirklich geheimen
Speicher: alles, was im Binary steckt, ist auslesbar.

Konsequenz für dieses Projekt — ehrlich benannt:

* Das Secret ist **nicht** einkompiliert. Du trägst es einmal in den
  Einstellungen ein; es landet ausschließlich im **iOS-Schlüsselbund** dieses
  Geräts (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`).
* Für **deinen eigenen Gebrauch auf deinem eigenen Gerät** ist das tragfähig
  und die einzige Variante, die ohne Server auskommt.
* Für eine **veröffentlichte App** wäre das nicht zulässig. Der korrekte Weg
  wäre ein kleiner Backend-Proxy, der das Secret hält und Code-Tausch sowie
  Refresh übernimmt (Abschnitt 7).

### 1.4 Was die App bewusst nicht tut

| Nicht umgesetzt | Grund |
|---|---|
| Werbung entfernen aus der Original-App | Die App wird nicht modifiziert |
| Premium-/Paywall-Inhalte freischalten | Zugriffsrechte kommen vom Konto, nicht vom Client |
| Blockierte oder geo-gesperrte Titel abspielen | `access: "blocked"` wird respektiert und als Schloss angezeigt |
| Fremde `client_id` aus einer anderen App mitschneiden | Verstoß gegen die API Terms |

---

## 2. Architektur

```
Cloudwave/
├── App/         CloudwaveApp (Objektgraph), RootView (Tabs + Mini-Player)
├── Core/        AppConfig (Endpunkte, Redirect-URI), Keychain, Formatierung
├── Auth/        PKCE (S256), AuthManager (OAuth 2.1), AuthError
├── API/         SoundCloudAPI (typisierter Client), Models, APIError
├── Player/      AudioPlayer (AVPlayer-Engine), StreamResourceLoader, NowPlaying
├── Features/    Library, PlaylistDetail, Search, Player, MiniPlayer, Settings
└── Assets.xcassets/
```

**OAuth 2.1 + PKCE.** Autorisierungscode-Flow über
`ASWebAuthenticationSession`, Redirect `cloudwave://soundcloud/callback`,
`code_challenge_method=S256`, `state`-Prüfung gegen CSRF. Refresh-Tokens sind
bei SoundCloud **Einmal-Tokens**: `AuthManager.validAccessToken()` serialisiert
Refreshes über genau einen laufenden Task und persistiert das neue Paar sofort,
sonst würde ein paralleler Request das Token verbrennen.

**Wiedergabe.** `AVPlayer` mit `AVAudioSession.Category.playback` und
`UIBackgroundModes: audio`. Lock-Screen und Control Center über
`MPNowPlayingInfoCenter` und `MPRemoteCommandCenter` (Play, Pause, Next,
Previous, Scrub). Unterbrechungen (Anrufe) und das Abziehen von Kopfhörern
sind im Code behandelt.

**Warum ein `StreamResourceLoader`?** `AVPlayer` kann keine eigenen
HTTP-Header setzen, die API verlangt aber `Authorization: OAuth <token>`.
Deshalb bekommt das Asset eine eigene URL (`cloudwave-stream://…`), und der
`AVAssetResourceLoaderDelegate` stellt jede Anfrage — inklusive
`Range`-Headern für Seeking — mit angehängtem Auth-Header gegen die echte
SoundCloud-URL. Bevorzugt wird ein **progressives** Transcoding statt HLS,
weil HLS-Manifeste absolute Kind-URLs enthalten, die den Loader umgehen würden.

---

## 3. Build: IPA erzeugen

### Variante A — GitHub Actions (empfohlen, kein Mac nötig)

1. Repository auf GitHub pushen (öffentlich = macOS-Runner kostenlos).
2. Der Workflow `.github/workflows/build-ipa.yml` startet automatisch.
3. Unter **Actions → Build unsigned IPA → Artifacts** liegt dann
   `Cloudwave-unsigned-ipa.zip` mit `Cloudwave-1.0.0-unsigned.ipa` und der
   `.sha256`-Prüfsumme. Für 1.0.0 ist genau das bereits geschehen.

Ein Release soll automatisch bei einem Tag-Push entstehen (ungeprüft):

```bash
git tag v1.0.0
git push origin v1.0.0
```

Die IPA hängt dann als Release-Asset an `v1.0.0` — für 1.0.0 nachweislich unter
<https://github.com/l39226155-bit/cloudwave-ios/releases/tag/v1.0.0>.

### Variante B — eigener Mac

```bash
./scripts/build-unsigned-ipa.sh
# → dist/Cloudwave-1.0.0-unsigned.ipa
```

Das Skript baut mit `CODE_SIGNING_ALLOWED=NO`, packt `Payload/` und schreibt
eine SHA-256-Prüfsumme. Genau dieses Skript hat den Release-Build erzeugt;
Voraussetzung ist nur Xcode mit iOS-SDK.

### Reproduzierbarkeit

* Version zentral in `VERSION`, wird per `MARKETING_VERSION` in den Build
  injiziert; `BUILD_NUMBER` ist überschreibbar (CI nutzt die Run-Nummer).
* Keine Swift-Package-Abhängigkeiten — nur Apple-Frameworks.
* Keine Build-Plugins, keine CocoaPods, kein Carthage.
* App-Icon deterministisch erzeugt: `python scripts/make-icon.py`.
* Exakte Byte-Gleichheit über verschiedene Xcode-Versionen ist bei Apple-Builds
  nicht garantiert. Belegt ist genau ein Lauf: macOS-15-Runner, Xcode 16,
  SHA-256 `1a763f5c…9ecc`.

### Projektstruktur prüfen

`Cloudwave.xcodeproj` nutzt eine *file-system-synchronized group*: jede
`.swift`-Datei unter `Cloudwave/` wird automatisch kompiliert, ohne dass die
PBX-Datei gepflegt werden muss. Prüfen und ggf. neu erzeugen:

```bash
python scripts/verify-project.py     # statische Konsistenzprüfung
brew install xcodegen && xcodegen generate   # PBX aus project.yml neu bauen
```

---

## 4. Einrichtung in der App

1. Auf <https://soundcloud.com/you/apps> eine Anwendung anlegen
   (Artist Pro erforderlich).
2. Als **Redirect-URI exakt** eintragen:
   `cloudwave://soundcloud/callback`
3. `client_id` und `client_secret` kopieren.
4. Cloudwave → **Einstellungen** → beide Werte eintragen → *Speichern*.
5. *Mit SoundCloud anmelden* → im SoundCloud-Login bestätigen.

Danach **soll** die Bibliothek Likes, eigene Uploads und Playlists zeigen, die
Suche Titel finden und die Wiedergabe im Hintergrund mit
Sperrbildschirm-Steuerung laufen. Der Code dafür kompiliert; ausprobiert wurde
keiner dieser Abläufe, weil die App nie gestartet wurde.

---

## 5. Sideloading

Vollständige Anleitung inklusive Windows-Schritten, Fehlermeldungen und
Grenzen: **[docs/INSTALL.md](docs/INSTALL.md)**

Kurzfassung: IPA in Sideloadly laden, eigene kostenlose Apple-ID eintragen,
installieren, danach auf dem iPhone unter *Einstellungen → Allgemein →
VPN & Geräteverwaltung* dem Profil vertrauen. Kostenlos signierte Apps laufen
**7 Tage**, maximal **3 Apps** gleichzeitig.

---

## 6. Bekannte Grenzen

* **Nicht gegen die Live-API getestet.** Ohne `client_id`/`client_secret` gab
  es in der Entwicklungsumgebung keinen Zugang; alle Endpunkte sind gegen die
  Dokumentation implementiert, nicht gegen echte Antworten verifiziert.
* **Kompiliert, aber nie gestartet.** Der CI-Lauf auf `macos-15` (Xcode 16)
  war erfolgreich, die IPA enthält ein arm64-Binary. Auf einem Gerät lief die
  App nie: kein Start, kein Login, keine Wiedergabe getestet. Zusätzlich lief
  die statische Prüfung `scripts/verify-project.py` grün durch.
* Endpunkte wie `me/likes/tracks` und `me/tracks` folgen dem dokumentierten
  Schema; bei Abweichungen liegt die Anpassung in `API/SoundCloudAPI.swift`.
* Kein Offline-Cache, kein Download, keine Playlist-Bearbeitung.
* Bei 401 nach abgelaufener Sitzung ist eine neue Anmeldung nötig.

---

## 7. Wenn du es veröffentlichen willst

Dann muss das Secret vom Gerät weg. Minimaler Umbau:

1. Kleiner Server (z. B. Cloudflare Worker) hält `client_secret`.
2. App schickt `code` + `code_verifier` an den Server; der tauscht ein und gibt
   nur das Access-Token zurück (Refresh ebenso).
3. Rate-Limits beachten: 50 Tokens / 12 h pro App, 30 Tokens / 1 h pro IP.

---

## 8. Rechtliches

Inoffizielles Projekt. Nicht mit SoundCloud verbunden, von SoundCloud nicht
unterstützt oder gebilligt. „SoundCloud" und alle Inhalte sind Marken bzw.
Eigentum ihrer jeweiligen Rechteinhaber. Die Nutzung der API unterliegt den
[API Terms of Use](https://developers.soundcloud.com/docs/api/terms-of-use);
ein Weiterverkauf oder eine kommerzielle Verbreitung dieser App ist damit
nicht vereinbar. Dieses Repository enthält keinen fremden Code und keine
Inhalte Dritter.
