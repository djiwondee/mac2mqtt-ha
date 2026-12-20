# Mac2MQTT-HA

[English](README.md) · **Deutsch**

<img src="dist/icon-1024.png" alt="Mac2MQTT-HA App-Symbol" width="96" align="right">

![mac2mqtt](docs/images/banner.svg)

Modernisierte Swift-Version von [`mac2mqtt`](https://github.com/bessarabov/mac2mqtt) für aktuelle macOS-Versionen. Der Mac meldet seinen Zustand per MQTT und nimmt Befehle an – ideal für Home Assistant.

- `mac2mqttd` = Dienst (MQTT + macOS-Steuerung)
- `mac2mqtt-ui` = Menüleisten-App (Start/Stopp/Neustart, Einstellungen, Logs)

![So funktioniert's: Menüleisten-App → mac2mqttd → MQTT → Home Assistant](docs/images/how-it-works.svg)

## Video

[![Video: „Dein Mac. In Home Assistant.“ – Mac2MQTT auf YouTube](docs/images/video-thumbnail.jpg)](https://youtu.be/dFKfCVW2rZc)

▶ **[Auf YouTube ansehen](https://youtu.be/dFKfCVW2rZc)** (ca. 3 Minuten): Installation über den Home-Assistant-Marketplace und alle Funktionen in Aktion. Dazu gibt es einen [40-Sekunden-Short](https://youtube.com/shorts/s4F8T1BCyOY).

## Schnellstart

1. Neueste Version unter [Releases](https://github.com/djiwondee/mac2mqtt/releases) laden oder selbst bauen (siehe unten) und `Mac2MQTT-HA.app` nach „Programme“ ziehen.
2. App starten → Menüleisten-Symbol → **Einstellungen**: MQTT-Host, Benutzer, Passwort und Computername eintragen.
3. Nach dem ersten Speichern bietet die App an, den Dienst zu starten (oder im Menü **Dienst starten**) – fertig. In MQTT erscheinen die Topics unter `mac2mqtt/<computerName>/…`.
4. Home Assistant findet den Mac von selbst, wenn dort die MQTT-Integration mit demselben Broker eingerichtet ist – dann gibt es pro Mac ein Gerät mit allen Entitäten. Mehr muss dort nicht installiert werden.

![Beispiel: Status-Topics mitlesen und Befehle senden](docs/images/mqtt-topics.svg)

## Updates

Die App fragt kurz nach dem Start und danach alle 24 Stunden bei GitHub nach neuen [Releases](https://github.com/djiwondee/mac2mqtt/releases) (oder sofort über **Nach Updates suchen …**). Gesucht wird das neueste Release mit einer Datei für den Prozessor dieses Macs: `Mac2MQTT-HA-ARM.zip` (Apple Silicon) oder `Mac2MQTT-HA-Intel_x64.zip` (Intel), sonst `Mac2MQTT-HA.zip` (beide). Eine neue Version meldet sie einmal und installiert sie nur, wenn du zustimmst; dann ersetzt sie sich selbst, startet neu und aktualisiert den Dienst.

Die eigene Versionsnummer steht nur in der Datei `VERSION`. Beim Bauen übernehmen sie App, Dienst und Home Assistant. `./build-app.sh` legt außerdem beide Release-Dateien in `dist/` ab.

### Umstieg von Mac2MQTT

Beim ersten Start kopiert Mac2MQTT-HA Einstellungen und Passwort von *Mac2MQTT*. War das eine frühere Version dieser App, übernimmt es auch den Dienst und räumt die alten Dateien weg; `Mac2MQTT.app` kann danach in den Papierkorb. Eine Installation des [Originals](https://github.com/dr-apple/mac2mqtt) bleibt unberührt – beende deren Dienst, bevor du diesen startest, denn beide benutzen dieselben Topics.

## Konfiguration (`~/Library/Application Support/Mac2MQTT-HA/mac2mqtt.yaml`)

```yaml
computerName: "my-macbook"

mqtt:
  host: "192.168.1.10"
  port: 1883
  username: "mac2mqtt"
  # Das Passwort speichert die App im Login-Schlüsselbund, nicht hier.
  # Nur beim Betrieb ohne App setzen; es hat dann Vorrang:
  # password: "geheim"
  useTLS: false
  keepAliveSeconds: 30

topics:
  base: "mac2mqtt"

homeAssistant:
  discovery: true
  discoveryPrefix: "homeassistant"
  suggestedArea: "Büro"   # optional
  language: "de"          # optional, „de“ oder „en“; sonst gilt die Sprache des Macs

apps:                       # nur diese lassen sich per MQTT starten
  - "Safari"
  - "com.apple.mail"

intervals:
  volumeSeconds: 2
  batterySeconds: 60
  displaySeconds: 5
  mediaSeconds: 1
```

**Passwort:** Die Menüleisten-App speichert das MQTT-Passwort im Login-Schlüsselbund (Eintrag `Mac2MQTT-HA`), nicht in dieser Datei; ein vorhandenes Passwort zieht beim Start der App dorthin um. Ohne die App kannst du `password` weiterhin hier setzen – ein Wert in der Datei hat Vorrang vor dem Schlüsselbund. Der Zugriff läuft über `/usr/bin/security`, deshalb können auch andere Programme unter deinem Benutzer den Eintrag lesen. Im Netzwerk schützt nur `useTLS: true` das Passwort.

**TLS:** Mit `useTLS: true` braucht der Broker ein Zertifikat, dem dieser Mac vertraut und das genau auf den unter `host` eingetragenen Namen ausgestellt ist; sonst verbindet sich der Dienst nicht. Der Broker muss TLS 1.2 unterstützen, der Port ist meist 8883.

Die Intervalle legen fest, wie oft der Zustand geprüft wird. Gesendet werden nur Änderungen; allein `status/alive` wird einmal pro Minute wiederholt.

Die Menüleisten-App schreibt diese Datei für dich; von Hand bearbeiten ist nur nötig, wenn du ohne App arbeitest.

## Funktionen

- Publiziert:
  - `status/alive`
  - `status/volume`
  - `status/mute`
  - `status/battery` (nur bei Macs mit internem Akku)
  - `status/power_source` (`ac_power` oder `battery`, nur bei Macs mit internem Akku)
  - `status/display` (`true` = Monitor an, `false` = Monitor aus)
  - `status/display_changed_at` (ISO-8601-Zeitstempel des letzten Monitor-Statuswechsels)
  - `status/locked` (`true` = Benutzer-Session ist gesperrt)
  - `status/media_playing` (`true` = Wiedergabe läuft, `false` = pausiert/gestoppt)
  - `status/media` (was läuft oder pausiert ist, als JSON: `{"app":"Musik","artist":"…","title":"…"}`; fehlende Angaben sind `null`; Home Assistant behält sie im Verlauf)
- Reagiert auf:
  - `command/volume` (ganze Zahl von `0` bis `100`)
  - `command/mute` (`true` oder `false`)
  - `command/sleep`
  - `command/shutdown` (fährt wie über das Apfel-Menü herunter; Apps mit ungesicherten Änderungen können das aufhalten)
  - `command/displaysleep`
  - `command/displaywake`
  - `command/display` (`sleep` oder `wake`)
  - `command/say` (Payload wird per macOS-Sprachausgabe vorgelesen; laufende Wiedergabe und Mute werden vorher pausiert/geändert und danach wiederhergestellt)
  - `command/notification` (Payload als Text oder JSON: `{"title":"Titel","message":"Text"}`; erscheint in der Mitteilungszentrale; als Dialog, solange die App noch keine Mitteilungen senden darf)
  - `command/screensaver` (`start` oder der Name eines nachinstallierten `.saver`)
  - `command/app` (App aus der Liste `apps` in der Konfiguration starten oder aktivieren)
  - `command/media_playback` (`play`, `pause` oder `toggle`)
  - `command/play_pause` (Alias für `toggle`)

Damit kannst du z.B. unter `<base>/<computerName>/status/display` sehen, ob mindestens ein angeschlossener Monitor aktiv ist, und unter `<base>/<computerName>/status/display_changed_at`, wann dieser Zustand zuletzt gewechselt hat.
Auf Macs ohne internen Akku werden `status/battery` und `status/power_source` nicht veröffentlicht; vorhandene retained Werte werden einmal gelöscht.
Befehle werden streng geprüft: Alles andere wird abgewiesen, ebenso retained gesendete Befehle. `sleep`, `shutdown`, `displaysleep` und `displaywake` erwarten ihren eigenen Namen als Payload. Jeder Befehl wird protokolliert, Texte nur mit ihrer Länge.
Der Media-Status hat ein eigenes Polling-Intervall (`intervals.mediaSeconds`, Standard: `1`), damit Play/Pause schneller erkannt wird als Display- oder Battery-Status.

Topic-Schema:

`<base>/<computerName>/status/...` und `<base>/<computerName>/command/...`

## Einfach als .app (Drag & Drop)

Der einfachste Weg:

```bash
cd mac2mqtt
./build-app.sh
```

Das erzeugt auf jedem Mac je eine App pro Prozessor:

- Intel: `dist/Intel/Mac2MQTT-HA.app`
- Apple Silicon: `dist/AppleSilicon/Mac2MQTT-HA.app`

Die zum eigenen Mac passende App dann einfach nach `Programme` ziehen.
Das App-Symbol wird dabei automatisch gesetzt.

Beim ersten `Dienst starten` in der Menu-Bar macht die App alles selbst:

- installiert `mac2mqttd` nach `~/Library/Application Support/Mac2MQTT-HA/`
- legt `~/Library/Application Support/Mac2MQTT-HA/mac2mqtt.yaml` an (falls nicht vorhanden)
- erzeugt und startet den `launchd` LaunchAgent

## Build (Entwicklung)

```bash
cd mac2mqtt
swift build -c release
```

Binaries liegen danach unter:

- `./.build/release/mac2mqttd`
- `./.build/release/mac2mqtt-ui`

Die Tests laufen mit `./run-tests.sh` (mit Xcode oder nur mit den Command Line Tools).

## Setup

1. Arbeitsordner anlegen:

```bash
mkdir -p "$HOME/Library/Application Support/Mac2MQTT-HA"
```

2. Daemon und Config kopieren:

```bash
cp ./.build/release/mac2mqttd "$HOME/Library/Application Support/Mac2MQTT-HA/"
cp ./mac2mqtt.yaml.example "$HOME/Library/Application Support/Mac2MQTT-HA/mac2mqtt.yaml"
chmod +x "$HOME/Library/Application Support/Mac2MQTT-HA/mac2mqttd"
```

3. `mac2mqtt.yaml` anpassen.

## Als Daemon starten (launchd)

Hinweis: Fuer User-Hintergrunddienste ist `LaunchAgents` der moderne und sichere Weg.

```bash
cp ./io.github.djiwondee.mac2mqtt-ha.daemon.plist ~/Library/LaunchAgents/io.github.djiwondee.mac2mqtt-ha.daemon.plist
```

Dann in der plist `USERNAME` ersetzen und laden:

```bash
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/io.github.djiwondee.mac2mqtt-ha.daemon.plist
launchctl enable gui/$(id -u)/io.github.djiwondee.mac2mqtt-ha.daemon
launchctl kickstart -k gui/$(id -u)/io.github.djiwondee.mac2mqtt-ha.daemon
```

Stoppen:

```bash
launchctl bootout gui/$(id -u)/io.github.djiwondee.mac2mqtt-ha.daemon
```

## Testlauf ohne launchd

```bash
"$HOME/Library/Application Support/Mac2MQTT-HA/mac2mqttd" --config "$HOME/Library/Application Support/Mac2MQTT-HA/mac2mqtt.yaml"
```

## Menu-Bar App starten (ohne Bundle)

Die UI verwaltet `launchd` für dich und schreibt Config/Plist automatisch an die richtigen Stellen.

```bash
cd mac2mqtt
./.build/release/mac2mqtt-ui
```

Dann in der Menu-Bar:

- `Status` zeigt, ob der Dienst läuft und mit dem Broker verbunden ist
- `Einstellungen` für MQTT, Poll-Intervalle, Bereich in Home Assistant und erlaubte Apps; Speichern startet einen laufenden Dienst neu
- `Dienst starten` / `Dienst stoppen` / `Dienst neu starten`
- `Logs` öffnet das Protokoll des Dienstes (`~/Library/Logs/mac2mqtt-ha.log`) im Standardprogramm für Log-Dateien, normalerweise „Konsole“. Ab 1000 KB wird es als `mac2mqtt-ha.log.0.bz2` archiviert; fünf Archive bleiben erhalten, so wie macOS es mit seinen eigenen Protokollen macht. Eine Zeile pro Ereignis im syslog-Stil: `2026-01-31T12:00:00+01:00 mein-mac mac2mqttd[123] <Notice>: Connected to MQTT`

Die App folgt der Systemsprache: Deutsch, sonst Englisch (Übersetzungen liegen in `Localization/`). Das Log ist immer Englisch. Ohne App-Bundle gestartet, ist auch die Oberfläche Englisch.

## Optional: UI als .app Bundle bauen

Wenn du die UI als klickbare App haben willst:

```bash
mkdir -p Mac2MQTT-HA.app/Contents/MacOS
cp ./.build/release/mac2mqtt-ui Mac2MQTT-HA.app/Contents/MacOS/mac2mqtt-ui
cat > Mac2MQTT-HA.app/Contents/Info.plist << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>mac2mqtt-ui</string>
  <key>CFBundleIdentifier</key>
  <string>io.github.djiwondee.mac2mqtt-ha</string>
  <key>CFBundleName</key>
  <string>Mac2MQTT-HA</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>LSUIElement</key>
  <true/>
</dict>
</plist>
EOF
open ./Mac2MQTT-HA.app
```

## Home Assistant

Nach jedem Verbinden sendet der Dienst eine retained Nachricht an `homeassistant/device/mac2mqtt_<id>/config` ([MQTT Device Discovery](https://www.home-assistant.io/integrations/mqtt/)). Daraus legt Home Assistant das Gerät mit seinen Entitäten an. `<id>` ist aus der Hardware-ID des Macs abgeleitet, deshalb übersteht das Gerät einen neuen Computernamen.

| Typ | Entitäten |
|---|---|
| `binary_sensor` | Alive, Display, Locked, Media playing |
| `sensor` | Display changed at; Media title, Media artist und Media app; Battery und Power source nur mit internem Akku |
| `number` | Volume |
| `switch` | Mute, Display power, Media playback |
| `button` | Play pause, Sleep, Display sleep, Display wake, Start screensaver, Shutdown |
| `select` | App (aus der Liste `apps`), Screensaver (installierte `.saver`); nur, wenn es etwas zur Auswahl gibt |
| `text` | Notification text, Say text: Text ins Feld tippen und Enter drücken (bis 255 Zeichen); das Feld zeigt kurz „…“ und ist dann wieder leer |
| `notify` | Notification, Say: für Automationen und längere Texte; Home Assistant zeigt dafür kein Eingabefeld |

Wenn der Mac schläft oder der Dienst endet, sind alle Entitäten „nicht verfügbar“. Nur **Alive** wechselt stattdessen auf „aus“.

Wer die HACS-Integration [mac2mqtt-for-home-assistant](https://github.com/dr-apple/mac2mqtt-for-home-assistant) benutzt hat, sollte sie entfernen, sonst gibt es jede Entität doppelt. Um den Mac dauerhaft aus Home Assistant zu entfernen, `discovery: false` setzen, den Dienst neu starten und das retained Discovery-Topic auf dem Broker löschen.

Eine Mitteilung aus einer Automation senden:

```yaml
action: notify.send_message
target:
  entity_id: notify.my_macbook_notification
data:
  message: "Es hat geklingelt"
```

Als Titel erscheint der Name des Zuhauses aus Home Assistant. Mit eigenem Titel:

```yaml
action: mqtt.publish
data:
  topic: mac2mqtt/my-macbook/command/notification
  payload: '{"title":"Haustür","message":"Es hat geklingelt"}'
```

## Fehlersuche

| Problem | Lösung |
|---|---|
| Keine Topics im Broker | In der Menüleiste **Logs** öffnen – meist falscher Host oder falsche Zugangsdaten. |
| Keine Mitteilungen | Die App einmal starten und Mitteilungen erlauben oder unter *Systemeinstellungen → Mitteilungen → Mac2MQTT-HA* einschalten. Auch ein Fokus kann sie zurückhalten. |
| Lautstärke/Medien reagieren nicht | macOS fragt beim ersten Mal nach Automations-/Bedienungshilfen-Rechten – zulassen. |
| `media_playing` stimmt nicht / Play setzt falsche App fort | Seit macOS 15.4 sperrt Apple „Now Playing“ für fremde Programme. mac2mqttd fragt es deshalb über `/usr/bin/perl` mit `libMac2MQTTNowPlaying.dylib` (liegt neben `mac2mqttd`) ab. In den Logs muss „Now Playing: helper started“ stehen. |
| Dienst startet nach Neustart nicht | `launchctl print gui/$(id -u)/io.github.djiwondee.mac2mqtt-ha.daemon` prüfen bzw. in der App erneut **Dienst starten**. |

## Lizenz

Siehe [LICENSE](LICENSE).
