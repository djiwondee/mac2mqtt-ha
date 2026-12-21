# Mac2MQTT for Home Assistant (Mac2MQTT-HA)

macOS-App mit Hintergrunddienst: meldet den Zustand des Macs an einen MQTT-Broker und führt MQTT-Kommandos auf dem Mac aus. Home Assistant bindet alles über die **Standard-MQTT-Integration mit Discovery** an. Eine eigene HA-Integration oder HACS-Komponente gibt es ausdrücklich nicht.

Eigenständiger Fork von `dr-apple/mac2mqtt` (Swift, MIT). Lizenzhinweise und Urheberschaft des Originals bleiben erhalten.

## Namen

- Datei-, Bundle- und Dienstname: `Mac2MQTT-HA`, Bundle-ID `io.github.djiwondee.mac2mqtt-ha`, LaunchAgent `io.github.djiwondee.mac2mqtt-ha.daemon` (siehe `Sources/Mac2MQTTCore/AppIdentity.swift`; `build-app.sh` prüft, dass beide übereinstimmen).
- Wo Menschen den Namen lesen (About, Update-Mitteilungen und -Dialoge, Release-Titel, README-Überschrift): **„Mac2MQTT for Home Assistant“ / „Mac2MQTT für Home Assistant“**. Menü „Mac2MQTT-HA beenden“ bleibt kurz.

## Architektur

| Teil | Ort | Aufgabe |
|---|---|---|
| Dienst `mac2mqttd` | `Sources/Mac2MQTTDaemon` | läuft als launchd-LaunchAgent, hält die MQTT-Verbindung (CocoaMQTT), publiziert Zustände, führt Kommandos aus |
| Menüleisten-App `mac2mqtt-ui` | `Sources/Mac2MQTTControl` | Einstellungen (SwiftUI, Stil der Systemeinstellungen), Verbindungsstatus, Autostart, installiert und aktualisiert den Dienst, Updater |
| Kern | `Sources/Mac2MQTTCore` | testbare Logik ohne Systemzugriff: Konfiguration (YAML), Discovery, Kommando-Parser, Versionen, Release-Auswahl, Logrotation |
| Schlüsselbund | `Sources/Mac2MQTTKeychain` | MQTT-Passwort im Anmelde-Schlüsselbund, nie im Klartext |
| Now Playing | `Sources/Mac2MQTTNowPlaying` | dynamische Bibliothek für Medieninformationen |
| Versions-Plugin | `Plugins/VersionPlugin` | reicht `VERSION` an App, Dienst und Home Assistant weiter |

Grundsätze:

- **Discovery:** eine retained Device-Discovery-Nachricht pro Mac unter `homeassistant/device/<id>/config` (nicht eine pro Entität), beim Start und nach jeder Wiederverbindung. Entitätsnamen in der Sprache des Macs (de/en), beim Speichern festgelegt. Alte Entity-IDs müssen nicht erhalten bleiben.
- **Verfügbarkeit:** Last Will und `status/alive`; vor Ruhezustand und Herunterfahren wird sauber „offline“ gesendet.
- **Kommandos:** feste Whitelist, strikte Payload-Prüfung in `Command.swift`, retained Kommandos werden abgelehnt. Keine beliebige Shell-Ausführung per MQTT. Apps nur aus der festen Liste in der Konfiguration (`select`). Jede Aktion wird protokolliert und der Zustand zurückgemeldet.
- **Ereignisse statt Polling:** Lautstärke, Batterie, Display, Sperre, Netzwerk usw. kommen über macOS-Benachrichtigungen (`SystemEvents.swift`, CoreAudio-Listener, IOKit-Power). Timer nur, wo es keine Ereignisse gibt.
- **Kamera:** Schnappschuss in einem kurzlebigen zweiten Prozess (`--snapshot`), ab Werk aus, Bild nicht retained, keine iPhone-Kameras. Die Kamera-Begründung steckt per Linker in der Programmdatei des Dienstes (`Package.swift`).
- **Updater:** prüft die GitHub-Releases des Forks (bei API-Limit 403 Rückfall auf den Release-Feed), wählt das ZIP für ARM oder Intel, installiert nach Bestätigung, App startet neu und aktualisiert den Dienst.
- **Blueprints:** nur, wo Discovery-Entitäten nicht reichen (`blueprints/script/wake_mac.yaml` für Wake-on-LAN).

Installierte Dateien: `~/Library/Application Support/Mac2MQTT-HA/`, `~/Library/LaunchAgents/io.github.djiwondee.mac2mqtt-ha.daemon.plist`, Log `~/Library/Logs/mac2mqtt-ha.log`.

## Bauen und testen

```bash
swift build
./run-tests.sh      # swift test, auch nur mit Command Line Tools
./build-app.sh      # beide Apps: dist/AppleSilicon, dist/Intel und die ZIPs
```

**Vorsicht:** Jeder gestartete `mac2mqtt-ui`-Build kopiert seinen Dienst in die echte Installation und startet ihn neu. Für End-to-End-Tests `AppIdentity.current` in einer Kopie ohne `.build` ändern und vorher mit `strings` prüfen, dass die Binärdateien den Testnamen tragen.

## Regeln

- **Push nur nach ausdrücklicher Freigabe** durch den Nutzer. Remote `origin` = `djiwondee/mac2mqtt-ha`. **Nie zu `upstream` (dr-apple) pushen.**
- Commits mit der GitHub-noreply-Adresse (ist als `user.email` im Repo gesetzt).
- Der Release-Workflow erzeugt nur **Entwürfe**; veröffentlicht wird von Hand auf GitHub.
- Oberfläche auf **Deutsch und Englisch** (`Localization/*.lproj/Localizable.strings`, Schlüssel = englischer Text). README nur Englisch, ohne Bilder/Videos, ohne direkten Vergleich mit dem Original.
- Tests ergänzen (vor allem Discovery-Payloads, Kommando-Parser, Kernlogik).
- `CHANGELOG.md` für Nutzer schreiben, nicht für Entwickler; ein Abschnitt `## <VERSION>` pro Version.
- **Leichtgewichtig:** wenig CPU, Speicher und Netzverkehr; keine Zusatzprogramme wie ffmpeg; teure Arbeit in kurzlebige Prozesse auslagern.
- Offene Entscheidungen vor der Umsetzung dem Nutzer vorlegen.

## Release-Ablauf

1. Version nur in `VERSION` setzen. Betas mit Buchstaben (`1.0b`, `1.0b2`, `1.1b`), finale Versionen ohne (`1.1`).
2. Abschnitt `## <VERSION>` in `CHANGELOG.md`. Eine finale Version sammelt automatisch die Abschnitte ihrer Betas (`.github/scripts/release-notes.py`).
3. Nach Freigabe auf `main` pushen. `.github/workflows/release-draft.yml` läuft auf `macos-15-intel`, testet, baut beide Varianten und hält einen Release-Entwurf mit Titel „Mac2MQTT for Home Assistant <VERSION>“ aktuell (Betas als Pre-Release, Fußtext aus `.github/release-footer.md`).
4. Der Nutzer veröffentlicht den Entwurf von Hand. Danach lässt der Workflow das Release in Ruhe, bis sich `VERSION` ändert.

## Offene Punkte (Stand 21.12.2026)

- **Version der nächsten Beta:** lokal `1.2b` (lesbarer Name in den Update-Dialogen, noch nicht gepusht). Der Nutzer schrieb „2.1b“; noch nicht bestätigt.
- **RTSP-Kamerastream** (Scope der nächsten Beta). Vorschlag: eigener kleiner RTSP-Server im Dienst, H.264 per VideoToolbox, Kamera in eigenem Prozess nur solange jemand zuschaut, ab Werk aus, Benutzer/Passwort aus dem Schlüsselbund, nur lokales Netz. Offene Fragen an den Nutzer:
  1. Einmalige Einrichtung in HA über „Generic Camera“ akzeptiert? (MQTT-Discovery kann keinen Videostream anlegen; Stream-Adresse käme als Sensor.)
  2. Kamera nur beim Zuschauen (empfohlen) oder dauerhaft mit leuchtender LED?
  3. Ton übertragen? (empfohlen: nein)
- **Siri:** vertagt.
- **Apple-Signatur/Notarisierung:** fehlt; macOS fragt nach Updates evtl. erneut nach Berechtigungen (siehe README „Updates“).
