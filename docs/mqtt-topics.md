# MQTT topics

[← Back to the README](../README.md)

Home Assistant takes care of these by itself. They are useful for other MQTT clients and for debugging. All topics start with `<base>/<computerName>/`, for example `mac2mqtt/my-macbook/status/volume`.

## State topics

| State topic | Values |
|---|---|
| `status/alive` | `true`, `false` |
| `status/volume` | `0` to `100` |
| `status/mute` | `true`, `false` |
| `status/brightness` | `0` to `100`, brightness of the built-in display; needs `display.brightness` |
| `status/display` | `true` if at least one display is on |
| `status/display_changed_at` | time of the last change, ISO 8601 |
| `status/mac_address` | MAC address for Wake-on-LAN, Ethernet before Wi-Fi |
| `status/ip_address` | IPv4 address of that interface |
| `status/wake_port` | UDP port for *Wake over the network*, only while it is on |
| `status/locked` | `true` if the session is locked |
| `status/media_playing` | `true`, `false` |
| `status/media` | JSON: `{"app":"Music","artist":"…","title":"…"}`, unknown values are `null` |
| `status/active_app` | name of the monitored app in front, otherwise `Other` or `Andere`; only with monitored apps |
| `status/app_running_<bundle ID>` | `true` while that monitored app is running; the bundle ID in lowercase with `_` instead of dots |
| `status/last_shortcut` | JSON with `state`, `shortcut`, `started_at` and `duration` in seconds; only with allowed shortcuts |
| `status/macos_update` | JSON with `installed_version` and `latest_version`; needs `softwareUpdates.enabled` |
| `status/pending_updates` | JSON: `{"count":1,"updates":["Safari 26.4"]}`, `count` is `null` while unknown |
| `status/updates_known` | `false` if macOS's last answer about updates was not understood |
| `status/backup_running` | `true`, `false`; this and the next four need `timeMachine.enabled` and a backup disk |
| `status/backup_phase` | `Ready`, `Preparing`, `Copying`, `Finishing`, `Other`, or their German names |
| `status/backup_progress` | `0` to `100` for the whole backup while looking for changes and copying, otherwise `None` |
| `status/backup_remaining` | minutes, estimated by macOS while copying, otherwise `None` |
| `status/backup_finished_at` | end of the last run the service has seen, ISO 8601, or `None` |
| `status/snapshot` | the last camera picture as binary JPEG, not retained |
| `status/screenshot` | the last picture of the screen as binary JPEG, not retained; needs `screenshot.enabled` |
| `status/last_screenshot` | `Ready`, `Succeeded`, `Locked`, `Display off`, `No window`, `Not allowed`, `Failed`, or their German names |
| `status/camera_stream` | `true` while the stream is switched on |
| `status/camera_stream_clients` | number of clients receiving the picture |
| `status/camera_stream_url` | the stream's RTSP address |
| `status/battery` | percent, only with an internal battery |
| `status/plugged_in` | `true` on the power adapter, `false` on battery, only with an internal battery |
| `status/charging` | `true` while the battery charges, only with an internal battery |

## Command topics

| Command topic | Payload |
|---|---|
| `command/volume` | `0` to `100` |
| `command/mute` | `true`, `false` |
| `command/brightness` | `0` to `100`, built-in display only; needs `display.brightness` |
| `command/display` | `wake`, `sleep` |
| `command/displaywake`, `command/displaysleep` | the command's own name |
| `command/sleep`, `command/shutdown`, `command/lock` | the command's own name |
| `command/media_playback` | `play`, `pause`, `toggle` |
| `command/play_pause` | any |
| `command/screensaver` | `start` or the name of an installed screen saver |
| `command/app` | an entry from `apps` |
| `command/shortcut/<id>` | `run`, or the text for a shortcut with text input; the ID in lowercase or uppercase, only from `shortcuts` |
| `command/macos_update` | `install`, opens Software Update on the Mac; needs `softwareUpdates.enabled` |
| `command/check_updates` | `check`; needs `softwareUpdates.enabled` |
| `command/snapshot` | the command's own name; needs `camera.snapshots` |
| `command/screenshot` | the command's own name; needs `screenshot.enabled` |
| `command/camera_stream` | `on`, `off`; needs `camera.stream.enabled` |
| `command/say` | text |
| `command/notification` | text, or JSON: `{"title":"…","message":"…"}` |

Anything else is rejected, and so are retained commands.
