# Settings

[← Back to the README](../README.md)

The **Settings** window covers everything most people need. It looks and works like System Settings. The sections below follow the sidebar.

There is no Save button. As in System Settings, changes apply right away: switches at once, text fields when you press Return or leave the field. A running service then restarts by itself.

## Overview

<img width="932" height="1130" alt="Screenshot 1 Overview" src="https://github.com/user-attachments/assets/2d6c2786-4780-48a6-a27c-400adbea7a79" />

Shows this Mac and all entities it creates in Home Assistant, grouped as a dashboard. It follows your changes right away, so you can see what turning on the camera or adding apps will add. The entity names appear as Home Assistant gets them, in the language set under *Home Assistant*. That language is fixed when you first set up the app, so the names can be in German while the rest of the window follows an English system language, or the other way round.

## Connection

<img width="932" height="1130" alt="Screenshot 2 Connection" src="https://github.com/user-attachments/assets/fcfb1cc2-cbad-4812-86f7-143f1f188118" />

The broker settings, sign-in, TLS and the topic base. The password goes to the keychain.

## Home Assistant

<img width="932" height="1130" alt="Screenshot 3 Home Assistant" src="https://github.com/user-attachments/assets/811242aa-6167-4cbc-b950-9a781f56d359" />

Whether the Mac is announced, its name, the area and the language of the entity names.

## Apps & Shortcuts

<img width="932" height="1130" alt="Screenshot 4 App and Shortcuts" src="https://github.com/user-attachments/assets/9f171571-f5ad-45d2-ac7b-60705a9511bc" />

One list of apps with three ticks. *Start* lets Home Assistant open the app; its *App* selection has the order of this list. *Monitor* shows Home Assistant whether the app is running, see [Monitored apps](features.md#monitored-apps). *Screenshot* allows its windows in a screenshot of the allowed apps, see [Screenshots](camera-and-screenshots.md#screenshots). An app without a tick is not saved. An app that is not found on this Mac stays on the list, but can only be started.

Below it is the list of your shortcuts, see [Shortcuts](features.md#shortcuts). It is read each time you open this section and starts with the shortcuts you have allowed. The search field only filters what you see; hidden shortcuts keep their ticks. An allowed shortcut that is no longer in the Shortcuts app is marked *Not found*.

## Camera & Screenshot

<img width="932" height="1130" alt="Screenshot 5 Camera and Screenshot" src="https://github.com/user-attachments/assets/ea7eca14-772e-416a-8daf-2ef4a428b8a6" />

Which camera to use, snapshots, and the camera stream with its address, user name, password, quality and allowed clients.

Below it, the switch for [screenshots](camera-and-screenshots.md#screenshots) and the *Capture area*.

<img width="595" height="208" alt="image" src="https://github.com/user-attachments/assets/a7ed4549-feb8-48c8-baa0-e7424a449ed7" />

## System

<img width="932" height="1130" alt="Screenshot 7 System" src="https://github.com/user-attachments/assets/65d28fbe-089c-4cfe-850b-525e2a36d813" />

The switches for [macOS updates](features.md#macos-updates), [Time Machine](features.md#time-machine) and [Wake over the network](waking.md#waking-the-mac-from-sleep).

## Security

<img width="932" height="1130" alt="Screenshot 8 Security" src="https://github.com/user-attachments/assets/b4395eea-f028-4b73-8fd0-69d0176c0861" />

The switches for the [unsupported features](features.md#unsupported-features), and the macOS permissions with their state and a button to each in System Settings.

## About

<img width="935" height="704" alt="Screenshot 9 About" src="https://github.com/user-attachments/assets/80b27461-6d7e-452d-8eba-ba7769b74f3f" />

Shows version, update check, whether betas are offered, and whether the app shows its symbol in the menu bar. Links lead to the instructions, the release notes of all versions, the issue tracker and the license.

## Configuration file

The settings are stored in `~/Library/Application Support/Mac2MQTT-HA/mac2mqtt.yaml`. If you edit the file by hand, choose **Restart Service** afterwards.

```yaml
computerName: "my-macbook"

mqtt:
  host: "192.168.1.10"
  port: 1883
  username: "mac2mqtt"
  useTLS: false
  keepAliveSeconds: 30

topics:
  base: "mac2mqtt"

homeAssistant:
  discovery: true
  discoveryPrefix: "homeassistant"
  suggestedArea: "Office"
  language: "en"

apps:
  - "Safari"
  - "com.apple.mail"

appMonitor:
  - "com.apple.Safari"

shortcuts:
  - id: "01234567-89AB-4CDE-8F01-23456789ABCD"
    name: "Desk lamp"
  - id: "01234567-89AB-4CDE-8F01-23456789ABCE"
    name: "Add to list"
    input: true

screenshot:
  enabled: false
  # area: "allowedApps"          # or "screen" (default), "frontApp"
  # apps: ["com.apple.iCal"]

wake:
  enabled: false
  # port: 40009

camera:
  snapshots: false
  # device: "<camera uniqueID>"   # optional, the settings offer a list
  stream:
    enabled: false
    # port: 8554
    # path: "camera"
    # resolution: "1280x720"       # or "1920x1080"
    # fps: 15                      # 1 to 30
    # bitrateKbps: 1500            # 250 to 8000
    # username: "mac2mqtt"
    # host: "my-mac.local"         # name in the published URL
    # allowedClients: ["192.168.1.10"]

display:
  brightness: false

lock:
  enabled: true

media:
  enabled: true

softwareUpdates:
  enabled: false

timeMachine:
  enabled: false
```

| Setting | Meaning |
|---|---|
| `computerName` | Name of the device in Home Assistant and part of every topic |
| `mqtt.useTLS` | Encrypts the connection; the port is then usually 8883 |
| `topics.base` | First part of every topic |
| `homeAssistant.discovery` | `false` keeps the Mac from announcing itself |
| `homeAssistant.discoveryPrefix` | Must match the prefix in Home Assistant's MQTT options |
| `homeAssistant.suggestedArea` | Optional; used only when the device is first created |
| `homeAssistant.language` | Optional; `en` or `de` for the entity names, otherwise the language of the Mac |
| `apps` | Apps that may be started, by name, bundle ID or path; empty means none |
| `appMonitor` | Bundle IDs of the apps whose state Home Assistant may see; empty means none, the default. See [Monitored apps](features.md#monitored-apps) |
| `shortcuts` | Shortcuts that may be run; empty means none, the default. `id` is the identifier from `shortcuts list --show-identifiers`, `name` is shown if macOS does not name the shortcut, and `input: true` lets Home Assistant send a text. See [Shortcuts](features.md#shortcuts) |
| `display.brightness` | `true` lets Home Assistant read and set the brightness of the built-in display; off by default. See [Unsupported features](features.md#unsupported-features) |
| `lock.enabled` | `false` turns off *Lock screen*; on by default. See [Unsupported features](features.md#unsupported-features) |
| `media.enabled` | `false` turns off media information and playback control; on by default. See [Unsupported features](features.md#unsupported-features) |
| `softwareUpdates.enabled` | `true` shows the updates of macOS in Home Assistant; off by default. See [macOS updates](features.md#macos-updates) |
| `timeMachine.enabled` | `true` shows the state of Time Machine in Home Assistant; off by default. See [Time Machine](features.md#time-machine) |
| `screenshot.enabled` | `true` lets Home Assistant take a picture of the screen; off by default. See [Screenshots](camera-and-screenshots.md#screenshots) |
| `screenshot.area` | `screen` (default), `frontApp` or `allowedApps`. With any other value no picture is taken |
| `screenshot.apps` | Bundle IDs of the apps that may be in the picture with `allowedApps`; empty means none, the default |
| `camera.snapshots` | `true` lets Home Assistant take a picture with the Mac's camera; off by default |
| `camera.device` | Optional; the camera for snapshots and the stream. Without it the built-in camera is used. If the chosen camera is not connected, nothing is taken |
| `camera.stream.enabled` | `true` lets Home Assistant switch the camera stream on; off by default. See [Camera stream](camera-and-screenshots.md#camera-stream) |
| `wake.enabled` | `true` lets the service wake the Mac when it receives a magic packet for it on the wake port; off by default. See [Waking the Mac from sleep](waking.md#waking-the-mac-from-sleep) |
| `wake.port` | UDP port for that, 1024 to 65535; default `40009` |
| `camera.stream.allowedClients` | Optional; IP addresses that may connect. Others are refused before they can try a password |

**Password.** The app keeps it in the login keychain (item `Mac2MQTT-HA`), not in the file. Other programs running under your user account can read that item too. If you run the service without the app, you can set `mqtt.password` in the file; it then takes precedence.

**TLS.** Without it, the password crosses the network unencrypted. The broker must offer TLS 1.2, with a certificate that this Mac trusts and that is issued for exactly the name you entered as `host`.
