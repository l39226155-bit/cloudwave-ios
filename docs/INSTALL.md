# Installation auf dem iPhone 11 (iOS 27.2)

Für die Installation brauchst du **kein bezahltes Apple-Developer-Konto** und
**keinen Mac**. Du signierst die App selbst mit deiner normalen Apple-ID.

> **Wichtig:** Die IPA ist echt und kompiliert (arm64, Xcode 16, CI-Lauf vom
> 26.11.2026), aber die App wurde **nie gestartet**. Ob Login, Bibliothek und
> Wiedergabe auf dem Gerät funktionieren, ist offen — diese Anleitung
> beschreibt den vorgesehenen Weg, nicht einen erprobten.

---

## Welche Dateien du brauchst

| Datei | Wofür |
|---|---|
| `Cloudwave-1.0.0-unsigned.ipa` | Die App selbst — als Asset am Release [v1.0.0](https://github.com/l39226155-bit/cloudwave-ios/releases/tag/v1.0.0) (492 KB, arm64, unsigniert) |
| `Cloudwave-1.0.0-unsigned.ipa.sha256` | Prüfsumme, um den Download zu verifizieren |
| Sideloadly (Windows/macOS) | Signiert und installiert die IPA |
| Deine Apple-ID + App-spezifisches Passwort* | Wird zum Signieren verwendet |

\* Sideloadly kann dein normales Passwort nutzen; bei aktivierter
Zwei-Faktor-Authentifizierung ist ein **App-spezifisches Passwort** von
<https://account.apple.com> der zuverlässigere Weg. Das Passwort geht an
Apple, nicht an Dritte — trotzdem gilt: nur die offizielle Sideloadly-Version
von <https://sideloadly.io> verwenden, nie eine „gepatchte" Kopie.

### Download prüfen (optional, empfohlen)

```bash
shasum -a 256 -c Cloudwave-1.0.0-unsigned.ipa.sha256
# oder unter Windows:
certutil -hashfile Cloudwave-1.0.0-unsigned.ipa SHA256
```

Der Wert muss identisch mit dem Inhalt der `.sha256`-Datei sein.

---

## Wie das Signieren funktioniert

Eine IPA ist nur ein ZIP mit dem Ordner `Payload/Cloudwave.app`. iOS startet
keine App, deren Code nicht signiert ist. Beim Sideloading passiert Folgendes:

1. Sideloadly liest deine Apple-ID und fordert bei Apple ein
   **Entwicklungszertifikat** für dein „Personal Team" an (kostenlos).
2. Apple stellt ein **Provisioning Profile** aus, das die Bundle-ID
   `io.cloudwave.app` an dein Gerät bindet.
3. Sideloadly signiert den App-Bundle-Code damit und installiert ihn über
   `usbmuxd` auf dem iPhone.
4. iOS prüft die Signatur beim Start und erlaubt den Start nur, solange
   Zertifikat und Profil gültig sind.

Deshalb ist die IPA aus diesem Repository **unsigniert**: Signieren kann nur
der Rechner, der deine Apple-ID kennt. Genau dafür ist das Artefakt gedacht.

---

## Schritt für Schritt (Windows)

### 1. Vorbereiten

* **iTunes** oder die **Apple Geräte**-App aus dem Microsoft Store installieren
  (liefert die USB-Treiber), zusätzlich **iCloud für Windows** (Bonjour).
* iPhone per **USB** anschließen, „Diesem Computer vertrauen" antippen,
  Code eingeben.
* iPhone entsperrt lassen.

### 2. Sideloadly starten

1. Sideloadly von <https://sideloadly.io> installieren und öffnen.
2. Unter **iOS Device** erscheint dein iPhone 11. Falls nicht: Kabel neu
   stecken, iTunes/Geräte-App einmal starten.
3. Die `.ipa` in das Feld **IPA** ziehen.
4. Unter **Apple ID** deine Apple-ID eintragen.
5. **Start** klicken. Beim ersten Mal fragt Sideloadly nach dem Passwort.

Wenn Sideloadly „Done." meldet, ist die App installiert.

### 3. Auf dem iPhone vertrauen

Die App lässt sich noch nicht starten — iOS blockiert unbekannte Entwickler:

1. **Einstellungen → Allgemein → VPN & Geräteverwaltung**
2. Unter *Entwickler-App* auf deine Apple-ID tippen
3. **„[Apple-ID] vertrauen"** → bestätigen

### 4. Entwicklermodus (iOS 16 und neuer, auch iOS 27)

Falls die App mit einem Hinweis auf den Entwicklermodus abbricht:

1. **Einstellungen → Datenschutz & Sicherheit → Entwicklermodus**
2. Einschalten, iPhone neu starten, Entsperrcode eingeben, bestätigen.

Der Schalter erscheint erst, nachdem mindestens einmal eine
Entwickler-signierte App installiert wurde.

### 5. Erststart

Cloudwave öffnen → **Einstellungen** → Client-ID und Client-Secret deiner
SoundCloud-Anwendung eintragen → *Speichern* → *Mit SoundCloud anmelden*.
Der Login **soll** im System-Dialog (ASWebAuthenticationSession) laufen und die
App danach automatisch zurückkehren. Auch das ist **ungeprüft** — die App wurde
nie gestartet.

---

## Grenzen der kostenlosen Signierung

Diese Limits kommen von Apple, nicht von der App. Kein Sideloading-Tool kann
sie umgehen.

| Limit | Kostenlose Apple-ID | Bezahltes Developer-Programm (99 $/Jahr) |
|---|---|---|
| Gültigkeit der App | **7 Tage** | bis 1 Jahr |
| Gleichzeitig installierte Apps | **3** | praktisch unbegrenzt |
| Neue App-IDs pro Woche | 10 | — |
| Geräte pro Konto | 3 | 100 |

Nach 7 Tagen startet die App nicht mehr („App nicht mehr verfügbar"). Lösung:

* **Erneut signieren**, ohne Datenverlust: Sideloadly mit derselben Apple-ID
  und derselben Bundle-ID über die bestehende Installation bügeln.
* **Automatisieren:** Sideloadly hat einen Auto-Refresh-Daemon, der Apps vor
  Ablauf neu signiert, solange der Rechner das iPhone per USB oder WLAN
  erreicht. AltStore Classic macht dasselbe über AltServer.

Der Schlüsselbund-Inhalt (also deine SoundCloud-Zugangsdaten) sollte beim
Neusignieren erhalten bleiben, weil die App nicht deinstalliert wird —
entsprechend dem dokumentierten iOS-Verhalten, nicht durch einen Test belegt.

### Weitere Einschränkungen

* **iCloud/Backup:** die App landet nicht in der iCloud-Sicherung.
* **Kein Push, keine Widgets, kein App-Store-Update.** Neue Versionen
  installierst du, indem du die neue IPA über die alte signierst.
* **Bundle-ID ändern** bricht die Verknüpfung zum Schlüsselbund — dann sind die
  Zugangsdaten erneut einzutragen. Nur nötig, wenn „Maximum App IDs"-Fehler
  auftreten.
* **iOS-Updates** können die Signatur ungültig machen; dann neu signieren.
* **Developer Mode** muss aktiv bleiben, sonst startet die App nicht.

---

## Fehlermeldungen und Lösungen

| Meldung | Ursache / Lösung |
|---|---|
| `Unable to install "Cloudwave"` | Gerät gesperrt oder Kabel getrennt → entsperren, neu verbinden |
| `maximum number of installed apps using a free developer profile` | 3-App-Limit → eine andere sideloaded App löschen |
| `The maximum number of apps for free development profiles has been reached` | 10 App-IDs/Woche verbraucht → bis zu 7 Tage warten |
| App startet und schließt sofort | Profil nicht vertraut (Schritt 3) oder Entwicklermodus aus (Schritt 4) |
| `Please sign in with the app-specific password` | App-spezifisches Passwort auf account.apple.com erzeugen |
| `AMFI: code signature invalid` | Bundle wurde nach dem Signieren verändert → IPA neu laden und erneut signieren |
| `AFCDeviceManager ... not found` | Apple-Treiber fehlen → iTunes bzw. „Apple Geräte" installieren |
| App startet, aber es gibt keine Musik | Zugangsdaten fehlen/falsch, oder das SoundCloud-Konto hat für den Titel keine Stream-Berechtigung |

---

## Was du erwarten kannst — und was nicht

**Kompiliert, aber nie gestartet:** Anmeldung per OAuth 2.1,
Likes/Uploads/Playlists laden, Suche, Wiedergabe im Hintergrund,
Sperrbildschirm- und Control-Center-Steuerung, keine Werbung, kein Tracking.
Der Code baut mit Xcode 16 zu einer arm64-App; ausprobiert wurde davon nichts.

**Nicht geprüft:** Kein Start auf einem Gerät, kein Login, keine Wiedergabe und
kein Test gegen die Live-API (dafür war kein API-Zugang vorhanden). Falls beim
ersten Start Fehler auftauchen, **sollen** sie laut Implementierung in der App
unter dem Player bzw. in der Bibliothek erscheinen; die passende Stelle im
Code ist `API/SoundCloudAPI.swift`.

**Nicht enthalten:** Downloads/Offline-Modus, Playlist-Bearbeitung, Upload,
Empfehlungen, personalisierte Startseite.
