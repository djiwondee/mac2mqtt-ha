# Mac2MQTT-HA

**English** · [Deutsch](README.de.md)

<img src="dist/icon-1024.png" alt="Mac2MQTT-HA app icon" width="96" align="right">

![mac2mqtt](docs/images/banner.svg)

A modernised Swift version of [`mac2mqtt`](https://github.com/bessarabov/mac2mqtt) for current macOS versions. Your Mac reports its state via MQTT and accepts commands – a perfect fit for Home Assistant.

- `mac2mqttd` = daemon (MQTT + macOS control)
- `mac2mqtt-ui` = menu bar app (start/stop/restart, settings, logs)

![How it works: menu bar app → mac2mqttd → MQTT → Home Assistant](docs/images/how-it-works.svg)

## Video

[![Video: “Dein Mac. In Home Assistant.” – Mac2MQTT on YouTube](docs/images/video-thumbnail.jpg)](https://youtu.be/dFKfCVW2rZc)

▶ **[Watch on YouTube](https://youtu.be/dFKfCVW2rZc)** (German, about 3 minutes): installation via the Home Assistant Marketplace and every feature in action. There is also a [40-second Short](https://youtube.com/shorts/s4F8T1BCyOY).

## Quick start

1. Download the latest version from [Releases](https://github.com/djiwondee/mac2mqtt/releases) or build it yourself (see below) and drag `Mac2MQTT-HA.app` to *Applications*.
2. Launch it → menu bar icon → **Settings**: enter MQTT host, user, password and computer name.
3. After the first save the app offers to start the service (or use **Start Service** in the menu) – done. The topics appear in MQTT under `mac2mqtt/<computerName>/…`.
4. Home Assistant finds the Mac by itself if its MQTT integration is set up on the same broker – you get one device per Mac with all entities. Nothing else needs to be installed there.

![Example: watching the status topics and sending commands](docs/images/mqtt-topics.svg)

## Features

Publishes:

- `status/alive`
- `status/volume`
- `status/mute`
- `status/battery` (only on Macs with an internal battery)
- `status/power_source` (`ac_power` or `battery`, only on Macs with an internal battery)
- `status/display` (`true` = monitor on, `false` = monitor off)
- `status/display_changed_at` (ISO-8601 timestamp of the last monitor state change)
- `status/locked` (`true` = user session is locked)
- `status/media_playing` (`true` = playing, `false` = paused/stopped)
- `status/media` (what is playing or paused, as JSON: `{"app":"Music","artist":"…","title":"…"}`; missing values are `null`; Home Assistant keeps them in its history)

Reacts to:

- `command/volume` (integer from `0` to `100`)
- `command/mute` (`true` or `false`)
- `command/sleep`
- `command/shutdown` (shuts down like the Apple menu; apps with unsaved changes can hold it up)
- `command/displaysleep`
- `command/displaywake`
- `command/display` (`sleep` or `wake`)
- `command/say` (payload is spoken with macOS text-to-speech; playback and mute are paused/changed before and restored afterwards)
- `command/notification` (payload as text or JSON: `{"title":"Title","message":"Text"}`; shown in Notification Center; as a dialog if the app may not send notifications yet)
- `command/screensaver` (`start` or the name of an installed `.saver`)
- `command/app` (launch or activate an app from the `apps` list in the configuration)
- `command/media_playback` (`play`, `pause` or `toggle`)
- `command/play_pause` (alias for `toggle`)

For example, `<base>/<computerName>/status/display` tells you whether at least one connected monitor is active, and `<base>/<computerName>/status/display_changed_at` when that last changed.
On Macs without an internal battery, `status/battery` and `status/power_source` are not published; existing retained values are cleared once.
Commands are checked strictly: anything else is rejected, and so are retained commands. `sleep`, `shutdown`, `displaysleep` and `displaywake` expect their own name as payload. Each command is logged, texts only with their length.
Media state has its own polling interval (`intervals.mediaSeconds`, default `1`) so play/pause is detected faster than display or battery state.

Topic scheme: `<base>/<computerName>/status/...` and `<base>/<computerName>/command/...`

## Updates

The app asks GitHub for new [releases](https://github.com/djiwondee/mac2mqtt/releases) shortly after launch and then every 24 hours (or right away via **Check for Updates …**). It looks for the newest release that has a file for the processor of this Mac: `Mac2MQTT-HA-ARM.zip` (Apple Silicon) or `Mac2MQTT-HA-Intel_x64.zip` (Intel), otherwise `Mac2MQTT-HA.zip` (both). A new version is announced once and installed only when you confirm; the app then replaces itself, restarts and updates the service.

The app's own version number is kept only in the file `VERSION`. The build passes it on to the app, the service and Home Assistant. `./build-app.sh` also creates both release files in `dist/`.

### Coming from Mac2MQTT

On first launch Mac2MQTT-HA copies the settings and the password from *Mac2MQTT*. If that was an earlier version of this app, it also takes over the service and removes the old files; then move `Mac2MQTT.app` to the Trash. An installation of the [original](https://github.com/dr-apple/mac2mqtt) is left alone – stop its service before you start this one, because both use the same topics.

## Configuration (`~/Library/Application Support/Mac2MQTT-HA/mac2mqtt.yaml`)

```yaml
computerName: "my-macbook"

mqtt:
  host: "192.168.1.10"
  port: 1883
  username: "mac2mqtt"
  # The app stores the password in the login keychain, not here.
  # Only set it when running without the app; it then takes precedence:
  # password: "secret"
  useTLS: false
  keepAliveSeconds: 30

topics:
  base: "mac2mqtt"

homeAssistant:
  discovery: true
  discoveryPrefix: "homeassistant"
  suggestedArea: "Office"   # optional
  language: "en"            # optional, "en" or "de"; default: the language of the Mac

apps:                       # only these can be started via MQTT
  - "Safari"
  - "com.apple.mail"

intervals:
  volumeSeconds: 2
  batterySeconds: 60
  displaySeconds: 5
  mediaSeconds: 1
```

**Password:** The menu bar app stores the MQTT password in the login keychain (item `Mac2MQTT-HA`), not in this file; an existing password is moved there when the app starts. Without the app you can still set `password` here – a value in the file takes precedence over the keychain. Access goes through `/usr/bin/security`, so other programs running as your user can read the item too. On the network only `useTLS: true` protects the password.

**TLS:** With `useTLS: true` the broker needs a certificate that this Mac trusts and that is issued for exactly the name entered as `host`; otherwise the daemon does not connect. The broker must support TLS 1.2, and the port is usually 8883.

The intervals set how often the state is checked. Only changes are sent; `status/alive` alone is repeated once a minute.

The menu bar app writes this file for you; you only need to edit it by hand when running without the app.

## Build as a drag & drop .app

```bash
git clone https://github.com/djiwondee/mac2mqtt
cd mac2mqtt
./build-app.sh
```

This builds one app per processor, on any Mac:

- Intel: `dist/Intel/Mac2MQTT-HA.app`
- Apple Silicon: `dist/AppleSilicon/Mac2MQTT-HA.app`

Drag the one matching your Mac to *Applications*. The icon is set automatically.

On the first **Start Service** in the menu bar the app does everything itself:

- installs `mac2mqttd` to `~/Library/Application Support/Mac2MQTT-HA/`
- creates `~/Library/Application Support/Mac2MQTT-HA/mac2mqtt.yaml` (if missing)
- creates and starts the `launchd` LaunchAgent

## Build (development)

```bash
swift build -c release
```

Binaries are then in `./.build/release/mac2mqttd` and `./.build/release/mac2mqtt-ui`.

Run the tests with `./run-tests.sh` (works with Xcode or just the Command Line Tools).

## Manual setup without the app

1. Create a working folder: `mkdir -p "$HOME/Library/Application Support/Mac2MQTT-HA"`
2. Copy daemon and config:

   ```bash
   cp ./.build/release/mac2mqttd "$HOME/Library/Application Support/Mac2MQTT-HA/"
   cp ./mac2mqtt.yaml.example "$HOME/Library/Application Support/Mac2MQTT-HA/mac2mqtt.yaml"
   chmod +x "$HOME/Library/Application Support/Mac2MQTT-HA/mac2mqttd"
   ```

3. Edit `mac2mqtt.yaml`.

### Run as a daemon (launchd)

For per-user background services, a `LaunchAgent` is the modern and safe way.

```bash
cp ./io.github.djiwondee.mac2mqtt-ha.daemon.plist ~/Library/LaunchAgents/io.github.djiwondee.mac2mqtt-ha.daemon.plist
```

Replace `USERNAME` in the plist, then load it:

```bash
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/io.github.djiwondee.mac2mqtt-ha.daemon.plist
launchctl enable gui/$(id -u)/io.github.djiwondee.mac2mqtt-ha.daemon
launchctl kickstart -k gui/$(id -u)/io.github.djiwondee.mac2mqtt-ha.daemon
```

Stop:

```bash
launchctl bootout gui/$(id -u)/io.github.djiwondee.mac2mqtt-ha.daemon
```

### Test run without launchd

```bash
"$HOME/Library/Application Support/Mac2MQTT-HA/mac2mqttd" --config "$HOME/Library/Application Support/Mac2MQTT-HA/mac2mqtt.yaml"
```

### Menu bar app without a bundle

The UI manages `launchd` for you and writes config/plist to the right places.

```bash
./.build/release/mac2mqtt-ui
```

In the menu bar:

- `Status` shows whether the service runs and is connected to the broker
- `Settings` for MQTT, poll intervals, Home Assistant area and the apps that may be started; saving restarts a running service
- `Start Service` / `Stop Service` / `Restart Service`
- `Logs` opens the service log (`~/Library/Logs/mac2mqtt-ha.log`) in the default app for log files, usually Console. At 1000 KB it is archived as `mac2mqtt-ha.log.0.bz2`; five archives are kept, like macOS does with its own logs. One line per event in syslog style: `2026-01-31T12:00:00+01:00 my-mac mac2mqttd[123] <Notice>: Connected to MQTT`

The app follows the system language: German, otherwise English (translations live in `Localization/`). The log is always in English. Started without an app bundle, the UI is in English too.

## Home Assistant

After every connect the daemon publishes one retained message to `homeassistant/device/mac2mqtt_<id>/config` ([MQTT device discovery](https://www.home-assistant.io/integrations/mqtt/)). Home Assistant creates the device and its entities from it. `<id>` is derived from the Mac's hardware ID, so the device survives a new computer name.

| Type | Entities |
|---|---|
| `binary_sensor` | Alive, Display, Locked, Media playing |
| `sensor` | Display changed at; Media title, Media artist and Media app; Battery and Power source only with an internal battery |
| `number` | Volume |
| `switch` | Mute, Display power, Media playback |
| `button` | Play pause, Sleep, Display sleep, Display wake, Start screensaver, Shutdown |
| `select` | App (from the `apps` list), Screensaver (installed `.saver` files); only if there is something to choose |
| `text` | Notification text, Say text: type into the field and press Enter (up to 255 characters); the field shows “…” and is then empty again |
| `notify` | Notification, Say: for automations and longer texts; Home Assistant shows no input field for them |

When the Mac sleeps or the daemon stops, all entities become unavailable, except **Alive**, which turns off.

If you used the HACS integration [mac2mqtt-for-home-assistant](https://github.com/dr-apple/mac2mqtt-for-home-assistant), remove it, otherwise every entity exists twice. To remove the Mac from Home Assistant for good, set `discovery: false`, restart the service and delete the retained discovery topic on the broker.

Send a notification from an automation:

```yaml
action: notify.send_message
target:
  entity_id: notify.my_macbook_notification
data:
  message: "Someone rang the bell"
```

The title is the name of your home in Home Assistant. With a title of its own:

```yaml
action: mqtt.publish
data:
  topic: mac2mqtt/my-macbook/command/notification
  payload: '{"title":"Front door","message":"Someone rang the bell"}'
```

## Troubleshooting

| Problem | Fix |
|---|---|
| No topics in the broker | Open **Logs** in the menu bar – usually a wrong host or credentials. |
| No notifications | Start the app once and allow notifications, or turn them on under *System Settings → Notifications → Mac2MQTT-HA*. A Focus can also hold them back. |
| Volume/media don't react | macOS asks for Automation/Accessibility permissions the first time – allow them. |
| `media_playing` is wrong / play resumes the wrong app | Since macOS 15.4 Apple blocks “Now Playing” for third-party processes. mac2mqttd therefore queries it through `/usr/bin/perl` with `libMac2MQTTNowPlaying.dylib` (next to `mac2mqttd`). The log must show “Now Playing: helper started”. |
| Service doesn't start after reboot | Check `launchctl print gui/$(id -u)/io.github.djiwondee.mac2mqtt-ha.daemon` or press **Start Service** in the app again. |

## License

MIT – see [LICENSE](LICENSE).
