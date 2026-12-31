# Installation, permissions and updates

[← Back to the README](../README.md)

The short version is in the [Quickstart](../README.md#quickstart).

## Opening the app the first time

The app is signed with this project's own certificate, not with one from Apple, and it is not notarized by Apple. macOS therefore blocks a copy downloaded from *Releases* the first time you open it, with a message that it cannot check the app for malicious software. Download it only from this repository's [Releases](https://github.com/djiwondee/mac2mqtt-ha/releases) page. To open it:

1. Open `Mac2MQTT-HA.app` in *Applications* once and close the message with **Done**.
2. Open *System Settings → Privacy & Security* and scroll down to *Security*. There is a line saying that Mac2MQTT-HA was blocked. Click **Open Anyway** and confirm with your password.
3. Open the app again and choose **Open** in the question that follows.

Since macOS 15, right-clicking the app and choosing **Open** no longer skips this step. If the button does not appear, open the app once more and look again.

If you prefer Terminal, this removes the download mark from the app instead, so that macOS opens it without asking:

```bash
xattr -dr com.apple.quarantine /Applications/Mac2MQTT-HA.app
```

This is only needed once. Updates that the app installs itself and an app you built yourself are not blocked.

**Little Snitch and similar tools** may warn about a suspicious process or a formally invalid code signature. That is expected, because the certificate is self-signed. To check that your copy comes from this project and was not changed, compare it with the project's certificate:

```bash
codesign --verify --strict -R='identifier "io.github.djiwondee.mac2mqtt-ha" and certificate leaf = H"3E0AA45EFCD7F11F30D228823B26DFD27881CEF5"' /Applications/Mac2MQTT-HA.app && echo "Signature OK"
```

If it does not print `Signature OK`, download the app again from *Releases*. Versions up to v2.3.0 and apps you built yourself do not carry this certificate. Its SHA-1 fingerprint is `3E0AA45EFCD7F11F30D228823B26DFD27881CEF5`.

## Coming from Mac2MQTT

On first launch the app copies the settings and the password. If they came from an earlier version of this app, it also takes over the service and removes the old files, and you can delete `Mac2MQTT.app`. Any other installation is left alone. Stop its service first, because both would use the same topics.

## Permissions

| Permission | Needed for |
|---|---|
| Notifications | showing notifications in Notification Center |
| Local network | reaching a broker in your network (macOS 15 and later) |
| Camera | snapshots and the camera stream; macOS asks only after you allow one of them |
| Screen recording | screenshots; the only one the app needs itself, not the service. macOS asks when you turn screenshots on |
| Automation | shutting down, and resuming playback in some players after *Say* |
| Accessibility | only if *Lock screen* has to fall back to the keyboard shortcut, see [Unsupported features](features.md#unsupported-features) |

You can change them later under *System Settings → Notifications* and *System Settings → Privacy & Security*. *Security* in the settings shows which of them the service, or the app for *Screen recording*, has: a tick for allowed, an orange mark for not allowed, a dashed circle for not allowed yet, and nothing where macOS gives no answer (for *Automation* while System Events is not running). For *Local network* the tick means that the service has reached a broker in your network. After a lost connection the mark is orange only if macOS reports the local network as blocked; otherwise there is none until the service is connected again.

## Updates

The app looks for a new release once a day and tells you with a notification. Click it, or choose **Check for Updates…** in the menu or under *About*, to see what is new and install it. A small window shows the download and the install, and you can cancel the download there. The app then replaces itself, restarts and updates the service. If something goes wrong, the window says why and can try again.

Betas are offered only if **Include beta versions** under *About* is on. Betas bring new features earlier and may still have bugs. Until you change the switch, it is on while a beta is installed and off for a final release. Turning it off does not go back to an older version: a beta stays installed until the next final release.

Before it installs an update, the app checks that the download is signed with this project's certificate and was not changed. Otherwise it does not install it.

The first update from v2.3.0 or earlier makes macOS ask once more for some permissions, mostly *Local network*, *Camera* and *Accessibility*, because it saw each of those versions as a new program. From v2.4.0 on all versions are signed with the same certificate. In our tests on an Intel and an Apple silicon Mac, macOS then kept the *Camera* permission and did not ask again. It may still ask in some cases, for example for the local network. If it asks, allow it again, or turn the entry off and on in *System Settings → Privacy & Security* if the service still has no access. Notifications are kept.

## The menu bar app

- shows whether the service is running and connected to the broker
- starts, stops and restarts the service
- has a settings window in the style of System Settings (see [Configuration](settings.md))
- opens the service log
- looks for new releases once a day, tells you with a notification, and installs them if you agree

The app is in English and German and follows the system language.

The service does not need the app. You can quit it, or turn off **Show in menu bar** under *About* in the settings. Opening the app from *Applications*, Spotlight or the Dock always opens the settings: with *Overview* while the service runs, otherwise with *Connection*, which shows why and can start it. As a login item or after an update the app starts quietly in the menu bar. Without the symbol it quits again when you close the window.

## Where things are installed

| What | Where |
|---|---|
| Service and settings | `~/Library/Application Support/Mac2MQTT-HA/`, the service is the file `Mac2MQTT-HA Service` |
| LaunchAgent | `~/Library/LaunchAgents/io.github.djiwondee.mac2mqtt-ha.daemon.plist` |
| Log | `~/Library/Logs/mac2mqtt-ha.log` |
| Password | login keychain, item `Mac2MQTT-HA`; the camera stream has an entry of its own |
| Settings of the app's window and updates | `~/Library/Preferences/`, the files `io.github.djiwondee.mac2mqtt-ha.plist` and `io.github.djiwondee.mac2mqtt-ha.daemon.plist` |
| File of the MQTT library | `~/Library/Preferences/`, one file whose name starts with `cocomqtt-mac2mqtt` |
| Update check | `~/Library/Caches/io.github.djiwondee.mac2mqtt-ha/` and `~/Library/HTTPStorages/io.github.djiwondee.mac2mqtt-ha/` |

### Uninstalling

To uninstall, choose **Stop Service**, quit the app, delete the device in Home Assistant and remove these items and the app.

Before v2.7.0 the MQTT library left an empty file in `~/Library/Preferences` at every start of the service. The service now removes those named `cocomqtt-mac2mqtt-had-…` by itself. Files named `cocomqtt-mac2mqttd-…` come from version 2.1 and earlier or from the original mac2mqtt. The service does not touch them; you can delete them if you no longer use either.
