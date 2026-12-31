# Mac2MQTT for Home Assistant

[![Version](https://img.shields.io/github/v/release/djiwondee/mac2mqtt-ha?label=version)](https://github.com/djiwondee/mac2mqtt-ha/releases/latest)
[![License](https://img.shields.io/github/license/djiwondee/mac2mqtt-ha)](LICENSE)
[![Downloads](https://img.shields.io/github/downloads/djiwondee/mac2mqtt-ha/total)](https://github.com/djiwondee/mac2mqtt-ha/releases)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-blue)](#quickstart)
[![Tests](https://github.com/djiwondee/mac2mqtt-ha/actions/workflows/tests.yml/badge.svg?branch=main)](https://github.com/djiwondee/mac2mqtt-ha/actions/workflows/tests.yml)

A lightweight macOS menu bar app with a background service that connects your Mac to Home Assistant over MQTT. In *Applications* it is called `Mac2MQTT-HA`. The Mac reports its state, and Home Assistant can control volume, display, media playback, notifications and more.

Home Assistant needs nothing but its standard [MQTT integration](https://www.home-assistant.io/integrations/mqtt/). The Mac shows up there by itself as one device with all its entities.

This is an unofficial project. It is not affiliated with Apple or Home Assistant.

## Why this app

Mac2MQTT-HA started as a fork and became a project of its own. These are the ideas behind it:

- **Home Assistant does the discovering.** The service describes the Mac and all its entities in one MQTT discovery message. There is no custom integration to install, update or repair after a Home Assistant release.
- **As little work as possible.** The service runs all day, so it should not be noticeable. It reads the state directly from macOS instead of starting command line tools over and over, and publishes a value only when it changes.
- **macOS reports changes, the service does not poll.** The service does not ask every few seconds whether something has changed. It uses the system events macOS offers and gets told about it: volume and mute at once, the display after about a second, battery, power adapter and charging on every change, and media from the apps that report it. Changes therefore arrive sooner, and the processor wakes up less often, which also saves battery on a MacBook. Only media from apps that report nothing, such as a browser tab, are checked every 5 seconds, and once a minute the service sends a sign of life and compares all values in case a message got lost. There are no intervals to set.
- **macOS does what macOS is good at.** `launchd` starts the service at login and restarts it after a crash, the keychain holds the password, Notification Center shows the messages, and the log opens in your default log viewer. The app does not bring its own version of any of these.
- **The service does not need the app.** The menu bar app sets things up and shows the status. You can quit it, and the Mac stays connected.
- **One native build per processor.** Each Mac gets only the code it can run, which keeps the app small. On Apple silicon the app runs natively and does not depend on Rosetta, which Apple supports for Intel apps [only up to macOS 27](https://developer.apple.com/news/?id=w5ngl9k2).
- **A fixed set of commands.** MQTT can trigger only the actions listed below, with strictly checked values. There is no command that runs a shell script, and apps and shortcuts can be started only if you put them on a list.
- **Honest availability.** The service signs off before the Mac sleeps or shuts down, and the broker does it if the connection breaks. Entities then become unavailable instead of showing old values.

## What you can do with it

A few ideas for automations in Home Assistant, all with the standard entities:

- **Part of your alarm system.** When the alarm is armed, switch on the Mac's camera stream; when it goes off, send a snapshot from the Mac to your phone.
- **See what it is doing.** Look at the screen of a Mac that is rendering, exporting or showing a dashboard, without walking over.
- **Nobody home.** Lock every Mac in the house and turn its display off once the last person leaves.
- **Away from the desk.** A locked Mac or a dark display is a sign that nobody is working there, so the office light or heating can go down.
- **A kinder battery.** Charge a MacBook through a smart plug only between 20 and 80 %, using its battery and power adapter sensors.
- **Spoken messages.** Let the Mac announce that the washing machine is done or someone is at the door. Music that is playing pauses for it and continues afterwards.
- **Messages on the screen.** Show Home Assistant alerts, such as an open window, in the Mac's Notification Center.
- **Start the day.** Wake the Mac on workday mornings with Wake-on-LAN and open the apps you need from your list.
- **Do not disturb.** Switch on a light outside the office while your video call app is running, and off again when it has quit.
- **The right light for the job.** Change the desk light when a certain app is in front, such as your photo editor.
- **Continue where you want to be.** Choose an app from Home Assistant while the Mac is locked, and it is in front as soon as you have unlocked it.
- **Your own shortcuts.** Press a button in Home Assistant to run a shortcut on the Mac, for example to set a Focus or arrange your windows.
- **Text for a shortcut.** Send a line from Home Assistant to a shortcut that adds it to your notes or reminders.
- **Know when it worked.** Get a message on your phone when a shortcut has failed.
- **Updates at a glance.** See macOS updates for every Mac next to those of Home Assistant, and get a reminder when one is waiting.
- **Let the backup finish.** Do not send the Mac to sleep while Time Machine is running, and get told when no backup has run for a few days.
- **Keep an eye on it.** Get told when a Mac stops answering, and see all Macs in the household on one dashboard.

## Features

### Entities in Home Assistant

<img width="932" height="1130" alt="Screenshot 1 Overview" src="https://github.com/user-attachments/assets/2d6c2786-4780-48a6-a27c-400adbea7a79" />

| Type | Entities |
|---|---|
| Binary sensor | Alive, Display, Locked, Media playing; on MacBooks also Power adapter (plugged in or unplugged) and Charging; one for each app you monitor; with Time Machine turned on also Backup running |
| Sensor | Media title, Media artist, Media app, Display changed at, MAC address, IP address; with *Wake over the network* also Wake port; on MacBooks also Battery; with the camera stream allowed also Camera stream clients and Camera stream URL; with monitored apps also Active app; with macOS updates turned on also Pending updates; with Time Machine turned on also Backup phase, Backup progress, Backup time remaining and Last backup run ended; with allowed shortcuts also Last shortcut; with screenshots turned on also Last screenshot |
| Number | Volume; on iMacs and MacBooks also Display brightness, if turned on |
| Switch | Mute, Display power, Media playback; with the camera stream allowed also Camera stream |
| Button | Play pause, Sleep, Lock screen, Display sleep, Display wake, Start screensaver, Shutdown; with camera snapshots turned on also Take snapshot; with screenshots turned on also Take screenshot; with macOS updates turned on also Check for updates; one for each shortcut you allow |
| Update | macOS update (only if turned on) |
| Image | Camera snapshot, Screenshot (each only if turned on) |
| Select | App (from your list), Screensaver (installed `.saver` files) |
| Text | Notification text, Say text: type and press Enter, up to 255 characters |
| Notify | Notification, Say: for automations, up to 2000 characters; one for each allowed shortcut with text input |

The entity names are in English or German. The app takes the language of the Mac when you first set it up and keeps it from then on, so the entities in Home Assistant stay the same when someone changes the system language. You can change it under *Home Assistant* in the settings.

### Monitored apps

<img width="932" height="1130" alt="Screenshot 4 App and Shortcuts" src="https://github.com/user-attachments/assets/9f171571-f5ad-45d2-ac7b-60705a9511bc" />

Home Assistant can show whether certain apps are running, for example to switch on a light while a video call app is open. Nothing is monitored until you tick *Monitor* for an app under *Apps & Shortcuts* in the settings.

- Each monitored app gets a binary sensor with its name, which is on while the app is running. An app that is open several times counts as running until the last one has quit.
- *Active app* holds the name of the monitored app in front. While any other app is in front, it says *Other* (*Andere* with German names). Apps you do not monitor are never named, neither in MQTT nor in the log.

The states are ordinary MQTT messages: whoever can read your broker sees when you use the monitored apps. macOS tells the service about every start, end and switch, so it does not poll, and no permission is needed.

When you stop monitoring an app, its entity disappears from Home Assistant.

### Shortcuts

Home Assistant can run shortcuts from Apple's Shortcuts app. Nothing can be run until you tick *Allow* for a shortcut under *Apps & Shortcuts* in the settings.

- Each allowed shortcut gets a button with its name.
- With *Text input* it gets a notify entity instead. The shortcut receives the message as its input, up to 2000 characters.
- *Last shortcut* is *Ready*, *Running*, *Succeeded*, *Failed* or *Cancelled*. Its attributes are the name of the shortcut, when it started and how many seconds it took. After a restart of the service it is *Ready* again.

**Before you allow a shortcut:** it can run scripts, change files and send data, and the service cannot check what it does. Anyone who may write to your MQTT broker can run the shortcuts you allow, and send any text to those with text input. Do not let a shortcut pass that text on to a script unchecked. Run each shortcut once on the Mac first, so that macOS can ask for the permissions it needs. A shortcut that asks a question waits until somebody answers it at the Mac.

One shortcut runs at a time, and up to five wait. The same one, with the same text, is not lined up twice. After ten minutes the service ends the run, as it does when the Mac goes to sleep; shortcuts that are waiting then are dropped. What a shortcut has already started in another app may go on.

The service publishes neither the output of a shortcut nor the text you send, and the log only has the length of the text. *Failed* means that macOS reported an error. To see which one, run the shortcut in the Shortcuts app.

The service tells shortcuts apart by their identifier, not by their name. A new name shows up in Home Assistant after the service has restarted. When you no longer allow a shortcut, its entity disappears from Home Assistant.

Shortcuts that iCloud syncs are available on each of your Macs. Allow them on every Mac that should run them; each one gets its own entities.

### macOS updates

<img width="932" height="1130" alt="Screenshot 7 System" src="https://github.com/user-attachments/assets/65d28fbe-089c-4cfe-850b-525e2a36d813" />

Home Assistant can show the updates macOS offers for this Mac. Turn it on under *System* in the settings; it is off by default.

- *macOS update* is an update entity, so Home Assistant lists it under *Settings* together with its own updates. On the page of the device it is under *Diagnostic*. It names the newest version of the macOS you have. A new major version, such as macOS 27 on a Mac with macOS 15, is only counted under *Pending updates*.
- **Install** installs nothing by itself. It opens Software Update on the Mac and shows a notification there. You look at the update and confirm it on the Mac.
- *Pending updates* is the number of all updates, including Safari and others. Their names are in the attribute `updates`.
- *Check for updates* makes macOS search at Apple, at most once a minute.

macOS searches for updates by itself, usually once a day. The service only asks for the result, after it starts and every 12 hours. If it does not understand the answer, *macOS update* becomes unavailable instead of claiming that the Mac is up to date.

### Time Machine

Home Assistant can show what Time Machine is doing. Turn it on under *System* in the settings; it is off by default and one of the [unsupported features](#unsupported-features). The entities appear only on a Mac with a backup disk set up in Time Machine.

- *Backup running* is on during a backup, and *Backup phase* says *Ready*, *Preparing*, *Copying*, *Finishing* or *Other*.
- *Backup progress* counts like System Settings. It has a value only while macOS looks for changes and copies files, and often jumps from below 100 % to the end.
- *Backup time remaining* is macOS's own estimate and often far off. Home Assistant therefore creates it disabled. To turn it on, open the Mac's device page in Home Assistant, show the entities that are not shown, click this one, and enable it in its settings.
- *Last backup run ended* is the end of the last run the service has seen itself. It does **not** say that the backup was successful, because macOS does not tell the service.

The service notices that a backup starts because macOS changes the settings file of Time Machine then. It asks for the state every 30 seconds while a backup is running, and otherwise only every ten minutes to be safe. It does not need *Full Disk Access*.

**Why the values differ a little from System Settings.** System Settings follows a backup all the time. The service asks every 30 seconds, to save energy and network traffic, so Home Assistant can be up to half a minute behind. Usually that is a few percent and a minute or two:

- *Backup progress* counts the same way as System Settings, in whole percent. When macOS copies many small files at once, it can move several percent between two values.
- *Backup time remaining* is rounded up to whole minutes. The estimate itself jumps: in our tests it changed by up to six minutes within 30 seconds, often went up instead of down, and was off by up to 26 minutes from the real end. Use it as a rough guide, not in automations. Home Assistant writes durations without a space, such as `5min`.

To react to the end of a backup, use *Backup running* or *Last backup run ended*.

### Menu bar app

- shows whether the service is running and connected to the broker
- starts, stops and restarts the service
- has a settings window in the style of System Settings (see [Configuration](#configuration))
- opens the service log
- looks for new releases once a day, tells you with a notification, and installs them if you agree

The app is in English and German and follows the system language.

The service does not need the app. You can quit it, or turn off **Show in menu bar** under *About* in the settings. Opening the app from *Applications*, Spotlight or the Dock always opens the settings: with *Overview* while the service runs, otherwise with *Connection*, which shows why and can start it. As a login item or after an update the app starts quietly in the menu bar. Without the symbol it quits again when you close the window.

## Quickstart

You need macOS 14 or later, an MQTT broker, and Home Assistant with the MQTT integration connected to that broker.

1. Download the file for your Mac from [Releases](https://github.com/djiwondee/mac2mqtt-ha/releases), or [build the app yourself](#build):
   - Apple silicon: `Mac2MQTT-HA-ARM.zip`
   - Intel: `Mac2MQTT-HA-Intel_x64.zip`
2. Unpack it, move `Mac2MQTT-HA.app` to *Applications* and open it. The first time, macOS blocks it; see [Opening the app the first time](#opening-the-app-the-first-time).
3. On the first start the settings open by themselves; later they open whenever you open the app, and you also find them in the menu bar under **Settings…**. Under *Connection*, enter the broker's host, user and password, and under *Home Assistant* a name for this Mac.
4. Close the window and let the app start the service.
5. Allow what macOS asks for (see [Permissions](#permissions)).

The menu now shows *connected to …*, and the Mac appears in Home Assistant under *Settings → Devices & services → MQTT*.

**Coming from Mac2MQTT?** On first launch the app copies the settings and the password. If they came from an earlier version of this app, it also takes over the service and removes the old files, and you can delete `Mac2MQTT.app`. Any other installation is left alone. Stop its service first, because both would use the same topics.

### Opening the app the first time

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

### Permissions

<img width="932" height="1130" alt="Screenshot 8 Security" src="https://github.com/user-attachments/assets/b4395eea-f028-4b73-8fd0-69d0176c0861" />

| Permission | Needed for |
|---|---|
| Notifications | showing notifications in Notification Center |
| Local network | reaching a broker in your network (macOS 15 and later) |
| Camera | snapshots and the camera stream; macOS asks only after you allow one of them |
| Screen recording | screenshots; the only one the app needs itself, not the service. macOS asks when you turn screenshots on |
| Automation | shutting down, and resuming playback in some players after *Say* |
| Accessibility | only if *Lock screen* has to fall back to the keyboard shortcut, see below |

You can change them later under *System Settings → Notifications* and *System Settings → Privacy & Security*. *Security* in the settings shows which of them the service, or the app for *Screen recording*, has: a tick for allowed, an orange mark for not allowed, a dashed circle for not allowed yet, and nothing where macOS gives no answer (for *Automation* while System Events is not running). For *Local network* the tick means that the service has reached a broker in your network. After a lost connection the mark is orange only if macOS reports the local network as blocked; otherwise there is none until the service is connected again.

### Unsupported features

A few features use ways that Apple does not officially support: internal functions of macOS that Apple does not document. After a macOS update they may stop working or behave differently. Use them at your own risk. If one fails, everything else keeps working. The settings list them under *Security*, and *Time Machine* under *System*.

Each one has its own switch there. After installing or updating, these defaults apply until you change them:

| Feature | Default | Setting in the file |
|---|---|---|
| *Display brightness* | **off** | `display.brightness` |
| *Lock screen* | **on** | `lock.enabled` |
| *Media* | **on** | `media.enabled` |
| *Time Machine* (under *System*) | **off** | `timeMachine.enabled` |

What each one depends on:

| Feature | Uses | Needs | If macOS no longer allows it |
|---|---|---|---|
| *Display brightness* | Apple's internal `DisplayServices` framework | a built-in display (iMac or MacBook), no permission | the slider has no effect, and the brightness is not restored |
| *Lock screen* | the internal function `SACLockScreenImmediate`, which the Apple menu uses too | no permission | the service presses ⌃⌘Q instead, which needs the *Accessibility* permission |
| *Media* | Apple's internal `MediaRemote` framework, since macOS 15.4 through a small helper in the system's `/usr/bin/perl` | *Automation*, only to resume some players after *Say* | the service can only tell whether something is playing, and may not be able to control it |
| *Time Machine* | the command `tmutil status`, which its manual does not mention | a backup disk, no permission | the entities keep their last state, and the log says so |

What a switch changes in Home Assistant:

| Feature | Entities that disappear when it is off | Also affected |
|---|---|---|
| *Display brightness* | *Display brightness* | *Display wake* no longer restores the brightness |
| *Lock screen* | *Lock screen* | nothing; the *Locked* sensor stays |
| *Media* | *Media playing*, *Media title*, *Media artist*, *Media app*, *Media playback*, *Play pause* | *Say* no longer pauses music that is playing, and the helper does not run |
| *Time Machine* | *Backup running*, *Backup phase*, *Backup progress*, *Backup time remaining*, *Last backup run ended* | nothing; the backups themselves are not touched |

The service also rejects the commands of a feature that is off, so other MQTT clients cannot use it either. Automations and dashboards that use these entities stop working until you turn the feature on again.

With *Display brightness* turned on, the service remembers the brightness before the display goes off. If the display is darker after *Display wake* from Home Assistant, the service raises it to that value again.

### Updates

<img width="935" height="704" alt="Screenshot 9 About" src="https://github.com/user-attachments/assets/80b27461-6d7e-452d-8eba-ba7769b74f3f" />

The app looks for a new release once a day and tells you with a notification. Click it, or choose **Check for Updates…** in the menu or under *About*, to see what is new and install it. A small window shows the download and the install, and you can cancel the download there. The app then replaces itself, restarts and updates the service. If something goes wrong, the window says why and can try again.

Betas are offered only if **Include beta versions** under *About* is on. Betas bring new features earlier and may still have bugs. Until you change the switch, it is on while a beta is installed and off for a final release. Turning it off does not go back to an older version: a beta stays installed until the next final release.

Before it installs an update, the app checks that the download is signed with this project's certificate and was not changed. Otherwise it does not install it.

The first update from v2.3.0 or earlier makes macOS ask once more for some permissions, mostly *Local network*, *Camera* and *Accessibility*, because it saw each of those versions as a new program. From v2.4.0 on all versions are signed with the same certificate. In our tests on an Intel and an Apple silicon Mac, macOS then kept the *Camera* permission and did not ask again. It may still ask in some cases, for example for the local network. If it asks, allow it again, or turn the entry off and on in *System Settings → Privacy & Security* if the service still has no access. Notifications are kept.

## Configuration

The **Settings** window covers everything most people need. It looks and works like System Settings, with these sections in the sidebar:

### Overview
Shows this Mac and all entities it creates in Home Assistant, grouped as a dashboard. It follows your changes right away, so you can see what turning on the camera or adding apps will add. The entity names appear as Home Assistant gets them, in the language set under *Home Assistant*. That language is fixed when you first set up the app, so the names can be in German while the rest of the window follows an English system language, or the other way round.

### Connection
The broker settings, sign-in, TLS and the topic base. The password goes to the keychain.

<img width="932" height="1130" alt="Screenshot 2 Connection" src="https://github.com/user-attachments/assets/fcfb1cc2-cbad-4812-86f7-143f1f188118" />

### Home Assistant
Whether the Mac is announced, its name, the area and the language of the entity names. 

<img width="932" height="1130" alt="Screenshot 3 Home Assistant" src="https://github.com/user-attachments/assets/811242aa-6167-4cbc-b950-9a781f56d359" />

### Apps
One list of apps with three ticks. *Start* lets Home Assistant open the app; its *App* selection has the order of this list. *Monitor* shows Home Assistant whether the app is running, see [Monitored apps](#monitored-apps). *Screenshot* allows its windows in a screenshot of the allowed apps, see [Screenshots](#screenshots). An app without a tick is not saved. An app that is not found on this Mac stays on the list, but can only be started.

Below it is the list of your shortcuts, see [Shortcuts](#shortcuts). It is read each time you open this section and starts with the shortcuts you have allowed. The search field only filters what you see; hidden shortcuts keep their ticks. An allowed shortcut that is no longer in the Shortcuts app is marked *Not found*.

### Camera & Screenshot

<img width="932" height="1130" alt="Screenshot 5 Camera and Screenshot" src="https://github.com/user-attachments/assets/ea7eca14-772e-416a-8daf-2ef4a428b8a6" />

Which camera to use, snapshots, and the camera stream with its address, user name, password, quality and allowed clients.

Below it, the switch for [screenshots](#screenshots) and the *Capture area*.

<img width="595" height="208" alt="image" src="https://github.com/user-attachments/assets/a7ed4549-feb8-48c8-baa0-e7424a449ed7" />

### System
The switches for [macOS updates](#macos-updates), [Time Machine](#time-machine) and [Wake over the network](#waking-the-mac-from-sleep).

### Security
The switches for the [unsupported features](#unsupported-features), and the macOS permissions with their state and a button to each in System Settings.

### About
Shows version, update check, whether betas are offered, and whether the app shows its symbol in the menu bar. Links lead to the instructions, the release notes of all versions, the issue tracker and the license.

There is no Save button. As in System Settings, changes apply right away: switches at once, text fields when you press Return or leave the field. A running service then restarts by itself.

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
| `appMonitor` | Bundle IDs of the apps whose state Home Assistant may see; empty means none, the default. See [Monitored apps](#monitored-apps) |
| `shortcuts` | Shortcuts that may be run; empty means none, the default. `id` is the identifier from `shortcuts list --show-identifiers`, `name` is shown if macOS does not name the shortcut, and `input: true` lets Home Assistant send a text. See [Shortcuts](#shortcuts) |
| `display.brightness` | `true` lets Home Assistant read and set the brightness of the built-in display; off by default. See [Unsupported features](#unsupported-features) |
| `lock.enabled` | `false` turns off *Lock screen*; on by default. See [Unsupported features](#unsupported-features) |
| `media.enabled` | `false` turns off media information and playback control; on by default. See [Unsupported features](#unsupported-features) |
| `softwareUpdates.enabled` | `true` shows the updates of macOS in Home Assistant; off by default. See [macOS updates](#macos-updates) |
| `timeMachine.enabled` | `true` shows the state of Time Machine in Home Assistant; off by default. See [Time Machine](#time-machine) |
| `screenshot.enabled` | `true` lets Home Assistant take a picture of the screen; off by default. See [Screenshots](#screenshots) |
| `screenshot.area` | `screen` (default), `frontApp` or `allowedApps`. With any other value no picture is taken |
| `screenshot.apps` | Bundle IDs of the apps that may be in the picture with `allowedApps`; empty means none, the default |
| `camera.snapshots` | `true` lets Home Assistant take a picture with the Mac's camera; off by default |
| `camera.device` | Optional; the camera for snapshots and the stream. Without it the built-in camera is used. If the chosen camera is not connected, nothing is taken |
| `camera.stream.enabled` | `true` lets Home Assistant switch the camera stream on; off by default. See [Camera stream](#camera-stream) |
| `wake.enabled` | `true` lets the service wake the Mac when it receives a magic packet for it on the wake port; off by default. See [Waking the Mac from sleep](#waking-the-mac-from-sleep) |
| `wake.port` | UDP port for that, 1024 to 65535; default `40009` |
| `camera.stream.allowedClients` | Optional; IP addresses that may connect. Others are refused before they can try a password |

**Password.** The app keeps it in the login keychain (item `Mac2MQTT-HA`), not in the file. Other programs running under your user account can read that item too. If you run the service without the app, you can set `mqtt.password` in the file; it then takes precedence.

**TLS.** Without it, the password crosses the network unencrypted. The broker must offer TLS 1.2, with a certificate that this Mac trusts and that is issued for exactly the name you entered as `host`.

### MQTT topics

Home Assistant takes care of these by itself. They are useful for other MQTT clients and for debugging. All topics start with `<base>/<computerName>/`, for example `mac2mqtt/my-macbook/status/volume`.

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

### Camera snapshots

Turn on **Allow camera snapshots from Home Assistant** in the settings and answer the question macOS asks. The Mac then gets a *Take snapshot* button and a *Camera snapshot* image in Home Assistant. Pressing the button takes one picture, which arrives after a few seconds. The green light next to the camera is on while that happens.

- The camera chosen under *Camera & Screenshot* is used, by default the built-in one. An iPhone is never used as a camera.
- Anyone who can write to the command topic on your broker can take a picture, and anyone who can read the state topics can see it. Use a broker password, and TLS if you do not trust the network.
- The picture does not stay on the broker. After a restart of Home Assistant the image is therefore empty until the next snapshot.

Take a picture in an automation and wait for it:

```yaml
- action: button.press
  target:
    entity_id: button.my_macbook_take_snapshot
- wait_for_trigger:
    - trigger: state
      entity_id: image.my_macbook_camera_snapshot
      not_to: "unavailable"
  timeout: "00:00:20"
```

### Screenshots

Turn on **Allow screenshots from Home Assistant** under *Camera & Screenshot* in the settings and allow *Screen Recording* when macOS asks. The Mac then gets a *Take screenshot* button, a *Screenshot* image and the sensor *Last screenshot* in Home Assistant.

- **Privacy.** The picture can show messages and open documents. *Allowed apps only* shows the least. Anyone who can write to the command topic on your broker can request it, and anyone who can read the state topics can see it. Use a broker password, and TLS if you do not trust the network.
- **Only on request.** There is one picture per press, at most one every 5 seconds. It is never stored on the Mac or the broker. After a restart of Home Assistant the image is empty until the next screenshot. Home Assistant or your phone may keep a picture you send in a notification.
- **What is in the picture.** Choose the *Capture area* below the switch. It can only be changed on the Mac, not from Home Assistant.

  | Capture area | The picture shows |
  |---|---|
  | *Entire screen* (default) | everything on the main display |
  | *App in front* | only the front window of the active app, on any display. If a dialog is in front, it shows the dialog. This can be any app, also your mail or a password manager |
  | *Allowed apps only* | the windows of the apps you tick under *Screenshot* in [Apps & Shortcuts](#apps), on the main display. Everything else is black, including the desktop, notifications, menu bar and Dock |

  With *Allowed apps only*, a window of an allowed app is shown even where another window covers it. Minimised windows and windows on another desktop are missing. If there is no window to show, there is no picture, and *Last screenshot* says *No window*.
- **Not while locked.** With a locked screen, a display that is off, or another user at the Mac there is no picture. *Last screenshot* says why. While a screen saver runs without locking the Mac, the picture shows the screen saver.
- **macOS asks again.** From time to time macOS asks whether the app may continue to record the screen. Until you answer at the Mac, screenshots can fail.
- **Managed Macs.** On a Mac managed by a company, the company can forbid screen recording.
- The picture is up to 1920 pixels wide and usually smaller than 0.6 MB. It is never larger than 1.5 MB, because Mosquitto 2.1 and later disconnects clients that send more than 2 MB at once.
- The app does not have to be running, but it has to stay where it was when you last opened it.

Example: a long export should be done by now. Take a picture and send it to your phone, or say why there is none:

```yaml
- action: button.press
  target:
    entity_id: button.my_macbook_take_screenshot
- wait_for_trigger:
    - trigger: state
      entity_id: image.my_macbook_screenshot
      not_to: "unavailable"
  timeout: "00:00:20"
- if: "{{ wait.trigger is not none }}"
  then:
    - action: notify.mobile_app_my_phone
      data:
        message: "This is what the Mac shows"
        data:
          image: "{{ state_attr('image.my_macbook_screenshot', 'entity_picture') }}"
  else:
    - action: notify.mobile_app_my_phone
      data:
        message: "No screenshot: {{ states('sensor.my_macbook_last_screenshot') }}"
```

### Camera stream

The Mac can show its camera as a live video in Home Assistant, for example as part of an alarm system. The service then runs a small RTSP server in the local network. Picture only, no sound.

<img width="932" height="1090" alt="Screenshot 2026-12-22 at 08 20 22" src="https://github.com/user-attachments/assets/a1e90d24-74ce-416d-8256-762ce82de395" />

1. In the settings under *Camera & Screenshot*, choose the camera and turn on **Allow the live stream from Home Assistant**. A random password is created and kept in the keychain.
2. In Home Assistant, add the integration *Generic Camera* once: enter the **URL** from the settings as *Stream source*, the **user name** and **password** below it, set *Authentication* to **digest** and *RTSP transport protocol* to **TCP**. Leave *Still image URL* empty.
3. Switch the stream on with the *Camera stream* switch of the Mac's device. Home Assistant then shows the picture.

How it behaves:

- The switch is always off after the Mac restarts or wakes, and after the service restarts. It has to be switched on on purpose.
- Switching it on starts the server, not the camera. The camera only runs while a client receives the picture and stops 10 seconds after the last one. The green light is on while the camera runs. While it runs, the Mac does not go to sleep on its own; the display may still turn off and lock. Snapshots and the stream work with the display off and the screen locked.
- At most two clients at the same time. Only TCP is offered.
- The video is H.264, made by the Mac's hardware encoder where there is one. 1280×720 at 15 frames per second and 1.5 Mbit/s needs about 2 to 3 % CPU on an Intel iMac. Resolution, frame rate and bit rate can be changed under *Camera*; they cost network bandwidth for each client, not on the broker.
- **Security.** The stream is meant for the local network. It uses Digest authentication, so the password does not cross the network in plain text, but the video itself is not encrypted. Enter Home Assistant's address under *Allowed clients* (the settings suggest the broker's address), so that no other device can even try a password. After a wrong password the answer is delayed, and after three wrong tries the connection closes. Do not forward the port to the internet.
- **New password.** *New…* next to the password creates another one. Enter it in Generic Camera afterwards.
- If the chosen camera is not connected, the stream gives no picture instead of using another camera. An iPhone is never used.

### Waking the Mac from sleep

A sleeping Mac is not connected to the broker, so no MQTT command can wake it. Home Assistant wakes it with a Wake-on-LAN magic packet instead. The MAC and IP address stay visible in Home Assistant while the Mac sleeps.

On the Mac, turn on *Wake for network access* under *System Settings → Energy* (on a MacBook: *Battery → Options*). Then there are two ways, and the blueprint below uses both:

- **Classic Wake-on-LAN** goes to the network card. It is the way for a Mac on Ethernet and also wakes a Mac that is completely off the network while it sleeps.
- **Wake over the network** goes to the Mac2MQTT-HA service. It is the way for a MacBook with Wi-Fi only. Such a Mac can keep Wi-Fi connected while it sleeps, and the service keeps running, but its Wi-Fi card ignores a magic packet. Turn it on under *System → Waking* in the settings. The service then accepts a magic packet for this Mac on a UDP port (40009 unless you change it), but only from the local network and only if it carries this Mac's MAC address; anything else is dropped. Repeated packets wake it at most once every 10 seconds. It wakes the Mac fully and reports the port as the *Wake port* sensor.

A classic magic packet wakes the Mac only in the background: the display stays off, and without anything else to do the Mac goes back to sleep after a short while. The service notices such a wake, connects and reports the Mac as online, so that *Display wake* can wake it fully. Timed wakes that macOS does for maintenance every few hours are left alone, so the Mac does not show up in Home Assistant each time.

The blueprint `blueprints/script/wake_mac.yaml` handles all of this. Add the *Wake on LAN* integration under *Settings → Devices & services*, then import the blueprint from this address:

```
https://github.com/djiwondee/mac2mqtt-ha/blob/main/blueprints/script/wake_mac.yaml
```

Create a script from it and pick the Mac's *MAC address*, *Alive* and *Display wake* entities. For *Wake over the network* also pick *IP address* and *Wake port*; to be able to turn the display off, pick *Display sleep*. Running the script sends the packets every 15 seconds until the Mac is online, then handles the display. If the Mac is online already, it only handles the display. If the Mac does not come online in time, the script ends with an error and shows a notification in Home Assistant, so a failed wake does not go unnoticed.

What happens with the display is set in the script, and a single run can choose differently by passing `display`: `on`, `off` (for example to take a camera snapshot or watch the stream with the screen dark and locked) or `unchanged`:

```yaml
action: script.wake_my_mac
data:
  display: "off"
```

Waking turns the display on, so with `off` or `unchanged` the script turns it off again right after the Mac is online; this needs *Display sleep* in the script. On a Mac that is already online, `unchanged` leaves the display alone.

If only the display is off, the Mac is still connected and *Display wake* alone is enough.

#### A wake button on the Mac's device

The discovery entities cannot wake a sleeping Mac by themselves, because the service is not connected then. A template button ties the script to the Mac's device, so that *Wake up* sits next to the other entities of the Mac: on its device page, in dashboards, in automations and for voice assistants. An example for a Mac called *Office Mac*, with a script `script.office_mac_wake` made from the blueprint:

1. Under *Settings → Devices & services → Helpers*, choose *Create helper → Template → Template a button*.
2. Name it *Wake up* and pick the Mac's MQTT device under *Device*. Home Assistant names the button after the device, here `button.office_mac_wake_up`.
3. Under *Actions*, add *Script: Turn on* with the script as target. To choose the display for this button, pass `display` as a variable (switch the action to YAML for that):

   ```yaml
   action: script.turn_on
   target:
     entity_id: script.office_mac_wake
   data:
     variables:
       display: "on"
   ```

4. Under *Advanced options*, set *Availability template* so that the button is only usable once Home Assistant knows the Mac's MAC address:

   ```
   {{ has_value('sensor.office_mac_mac_address') }}
   ```

*Script: Turn on* starts the script and returns at once, so the button does not wait the whole waiting time while the Mac wakes. The script itself shows the notification if the wake fails.

A second button on the same device can wake the Mac with a dark screen, for example *Wake for camera* with `display: "off"`. An automation can do the same before it takes a snapshot when the alarm goes off:

```yaml
triggers:
  - trigger: state
    entity_id: alarm_control_panel.home
    to: triggered
actions:
  - action: script.office_mac_wake
    data:
      display: "off"
  - action: button.press
    target:
      entity_id: button.office_mac_take_snapshot
```

Calling the script directly, as here, waits until the Mac is online, so the snapshot follows only once the Mac can take it. If the Mac does not wake, the script ends with an error and the automation stops there.

Limits:

- Whether a MacBook can be woken on battery is decided by *Wake for network access* in *System Settings → Battery → Options*: *Only on Power Adapter*, *Always* or *Never*. Mac2MQTT-HA adds no limit of its own. With *Always*, a MacBook with Apple silicon also woke on battery in tests, but less reliably than on the power adapter.
- After a long sleep a Mac can go into standby and drop the network completely. Then nothing wakes it over the network. When that happens depends on the model.
- The private Wi-Fi address macOS uses per network is no problem. The service reports the address the Mac actually uses in that network.
- *Power Nap* does not help: during its wake-ups macOS runs only its own services.

### Battery and power adapter

On a MacBook, *Power adapter* shows *Plugged in* or *Unplugged*, and *Charging* whether the battery is charging right now. Home Assistant shows these states in its own language. A MacBook can be plugged in and still not charge, for example when it is full or when macOS holds the battery at 80 % to protect it.

Up to version 1.0b there was a *Power source* sensor with values like `ac_power`. Home Assistant cannot translate such values, so the service now removes it. Automations that used it should use *Power adapter* instead.

### Using it in Home Assistant

Entity IDs depend on the name of your Mac, so replace the ones in these examples with yours.

The Mac offers two `notify` entities, *Notification* and *Say*. Both work with the standard action `notify.send_message`, so they can be used in automations and scripts like any other notification service. *Notification* shows a message in Notification Center on the Mac. *Say* reads the text aloud with the system voice set on the Mac. Music or video that is playing pauses for it, and a muted Mac is unmuted for the moment. The two text fields *Notification text* and *Say text* do the same from a dashboard.

Send a notification from an automation. The title is the name of your home:

```yaml
action: notify.send_message
target:
  entity_id: notify.my_macbook_notification
data:
  message: "Someone rang the bell"
```

With a title of its own:

```yaml
action: mqtt.publish
data:
  topic: mac2mqtt/my-macbook/command/notification
  payload: '{"title":"Front door","message":"Someone rang the bell"}'
```

Let the Mac say something, for example when the washing machine is done:

```yaml
action: notify.send_message
target:
  entity_id: notify.my_macbook_say
data:
  message: "The washing machine is done"
```

The text is read aloud at the volume the Mac is set to. Raise the volume first with `number.set_value` on the *Volume* entity if it should be heard across the room.

Run a shortcut, here one that turns off a lamp and one that adds a line to a list:

```yaml
- action: button.press
  target:
    entity_id: button.my_macbook_desk_lamp
- action: notify.send_message
  target:
    entity_id: notify.my_macbook_add_to_list
  data:
    message: "Milk"
```

The next section shows how to build a shortcut for the second one. Act when a shortcut has failed:

```yaml
triggers:
  - trigger: state
    entity_id: sensor.my_macbook_last_shortcut
    to: "Failed"
```

With German entity names the state is `Fehlgeschlagen`.

Keep the Mac awake for its backup: this condition in the automation that sends it to sleep only lets it through while no backup is running.

```yaml
conditions:
  - condition: state
    entity_id: binary_sensor.my_macbook_backup_running
    state: "off"
```

A small dashboard section with [Mushroom](https://github.com/piitaya/lovelace-mushroom) cards:

```yaml
type: vertical-stack
cards:
  - type: custom:mushroom-title-card
    title: My MacBook
  - type: custom:mushroom-number-card
    entity: number.my_macbook_volume
    display_mode: slider
  - type: horizontal-stack
    cards:
      - type: custom:mushroom-entity-card
        entity: switch.my_macbook_display_power
        tap_action:
          action: toggle
      - type: custom:mushroom-entity-card
        entity: switch.my_macbook_media_playback
        tap_action:
          action: toggle
  - type: custom:mushroom-entity-card
    entity: sensor.my_macbook_media_title
  - type: entities
    entities:
      - text.my_macbook_notification_text
      - text.my_macbook_say_text
```

#### Sending a text to a shortcut

A shortcut with *Text input* is a `notify` entity, so the standard action `notify.send_message` runs it and passes the message on. This example shows the text as a notification on the Mac. Once it works, replace the notification with whatever you want to do with the text, such as *Add New Reminder*.

1. In the Shortcuts app, create a shortcut and call it *Show text*.
2. Add the action *Show Notification* and delete the text it suggests.
3. Control-click the empty text field and choose *Insert Variable > Shortcut Input*. A block that receives the input appears at the top. Let it accept *Text*, and choose *Continue* for the case that there is no input.
4. Run the shortcut once in the Shortcuts app and allow notifications if macOS asks. The notification is empty this time.
5. In the settings of Mac2MQTT-HA, open *Apps & Shortcuts*, search for the shortcut and tick *Allow* and *Text input*.
6. In Home Assistant, open the developer tools, choose *Actions*, switch to YAML mode and run the action below. `notify.my_macbook_show_text` is a placeholder: the real ID is made of the name of your Mac and of the shortcut, and starts with the area if Home Assistant adds it. The entity picker shows it.

```yaml
action: notify.send_message
target:
  entity_id: notify.my_macbook_show_text
data:
  message: "Hello from Home Assistant"
```

The text appears on the Mac, and *Last shortcut* changes to *Succeeded*. In an automation the message can be a template. This one sends the name of a door that has been opened:

```yaml
triggers:
  - trigger: state
    entity_id:
      - binary_sensor.front_door
      - binary_sensor.garden_door
    to: "on"
actions:
  - action: notify.send_message
    target:
      entity_id: notify.my_macbook_show_text
    data:
      message: "{{ trigger.to_state.name }} has been opened"
```

Shortcuts like this one also run while the Mac is locked. Whether the lock screen shows the text of a notification or only that there is one is up to macOS: see *Show previews* under *Notifications* in System Settings.

#### Opening an app on a locked Mac

While the Mac is locked, macOS shows no app in front of the lock screen, and Home Assistant cannot unlock it on purpose. The app still starts right away, and the service brings it to the front as soon as you unlock the Mac. If you choose several apps, the last one comes to the front. After ten minutes the choice is forgotten.

Choosing an app does not turn the display on, so that an automation does not light up a dark room. If you want that, press *Display wake* first:

```yaml
sequence:
  - action: button.press
    target:
      entity_id: button.my_macbook_display_wake
  - action: select.select_option
    target:
      entity_id: select.my_macbook_app
    data:
      option: Safari
```

## Build

You need Swift 6, either from Xcode or from the Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/djiwondee/mac2mqtt-ha
cd mac2mqtt-ha
./build-app.sh
```

The script builds both versions on any Mac:

| Processor | Folder | Release file |
|---|---|---|
| Apple silicon | `dist/AppleSilicon` | `Mac2MQTT-HA-ARM.zip` |
| Intel | `dist/Intel` | `Mac2MQTT-HA-Intel_x64.zip` |

The app is called `Mac2MQTT-HA.app`. A beta carries the version in its file name, for example `Mac2MQTT-HA-beta.1.app`. The release files are only built with `./build-app.sh --release`, which is what GitHub does.

To update an installed app, quit it, replace it in *Applications* and open it again. It then updates the service.

For development:

```bash
swift build
```

```bash
./run-tests.sh
```

The version number is kept only in the file `VERSION`; the build passes it on to the app, the service and Home Assistant.

After every push to `main`, the GitHub Actions workflow *Tests* runs the tests on an Intel Mac. Only if it passes for that commit, a second workflow builds both apps there and keeps a release draft for the version in `VERSION` up to date. The notes come from the matching section in `CHANGELOG.md`; a final release such as `v2.2.0` also collects the sections of its betas (`v2.2.0-beta.1`, `v2.2.0-beta.2`, ...), so its notes cover everything since the last final release. A version with a pre-release part, such as `v2.2.0-beta.1`, becomes a pre-release. The second workflow never publishes: that is done by hand on GitHub, and after that it leaves the release alone until `VERSION` changes.

### Where things are installed

| What | Where |
|---|---|
| Service and settings | `~/Library/Application Support/Mac2MQTT-HA/`, the service is the file `Mac2MQTT-HA Service` |
| LaunchAgent | `~/Library/LaunchAgents/io.github.djiwondee.mac2mqtt-ha.daemon.plist` |
| Log | `~/Library/Logs/mac2mqtt-ha.log` |
| Password | login keychain, item `Mac2MQTT-HA`; the camera stream has an entry of its own |
| Settings of the app's window and updates | `~/Library/Preferences/`, the files `io.github.djiwondee.mac2mqtt-ha.plist` and `io.github.djiwondee.mac2mqtt-ha.daemon.plist` |
| File of the MQTT library | `~/Library/Preferences/`, one file whose name starts with `cocomqtt-mac2mqtt` |
| Update check | `~/Library/Caches/io.github.djiwondee.mac2mqtt-ha/` and `~/Library/HTTPStorages/io.github.djiwondee.mac2mqtt-ha/` |

To uninstall, choose **Stop Service**, quit the app, delete the device in Home Assistant and remove these items and the app.

Before v2.7.0 the MQTT library left an empty file in `~/Library/Preferences` at every start of the service. The service now removes those named `cocomqtt-mac2mqtt-had-…` by itself. Files named `cocomqtt-mac2mqttd-…` come from version 2.1 and earlier or from the original mac2mqtt. The service does not touch them; you can delete them if you no longer use either.

## Troubleshooting

Start with the status in the menu and with **Open Log**. Every connection, every command and every rejected command has its own line there. Each start of the service also writes one line with the settings it uses (never the password, only whether one is set). Since the service restarts after every change in the settings, you can see there what changed and when. The app adds its update checks and installs to the same log, marked `Mac2MQTT-HA` instead of `mac2mqtt-had`: a new version found, a failed check, and whether an update worked or the old version was kept. The log is archived at 1000 KB, and five archives are kept.

### macOS does not open the app

The app is not notarized by Apple, so macOS blocks a downloaded copy the first time. See [Opening the app the first time](#opening-the-app-the-first-time).

### "No connection", although the broker is running

On macOS 15 and later the service needs permission for the local network. Without it, the log shows `No route to host` even though other programs reach the broker. Check *System Settings → Privacy & Security → Local Network*. macOS can ask again after an update, see [Updates](#updates).

On a Mac that ran version 2.1 or earlier, the *Local Network* switch for the service may turn itself on again after you turn it off. We saw this on one Mac. The service stayed connected there, so macOS did not block it. The likely reason is that macOS still keeps an entry for the service under its old file name.

With TLS, the usual cause is the certificate: entering the broker's IP address fails if the certificate is issued for its host name.

### Connected, but no device in Home Assistant

- The log should say `Discovery published to homeassistant/device/…`. If that line is missing, discovery is turned off.
- The broker user may lack permission to write to `homeassistant/#`. Many brokers drop such messages silently, so the service cannot notice.
- The discovery prefix may differ from the one in Home Assistant's MQTT options.

### The Mac appears twice or comes back after deleting

Another app or integration that announces the same Mac creates a second device, so keep only one of them.

A deleted device comes back because the service announces the Mac after every connect. Turn off **Announce this Mac to Home Assistant** in the settings first, then delete the device. If it still returns, delete the retained discovery topic on the broker; its name is in the log.

### Old entity IDs after changing the name or language

Home Assistant forms entity IDs once, when it first sees an entity, and keeps them so that automations do not break. Rename them in Home Assistant if you want to. After a change of `computerName`, the state topics under the old name also remain on the broker until you delete them.

### Wake-on-LAN does not wake the Mac

- *Wake for network access* must be on, on a MacBook for the power source it is using.
- The script waits only as long as set. Check the Mac's *Alive* sensor to see whether it came online at all.
- Test it only once the Mac is really asleep, when its *Alive* sensor shows it as unavailable or off. A packet sent while the Mac is still going to sleep is ignored.
- Over Wi-Fi it depends on a sleep proxy (see [Waking the Mac from sleep](#waking-the-mac-from-sleep)). If you can, use Ethernet.
- A MacBook with Wi-Fi only on battery cannot be woken over the network. On the power adapter, let it turn off only the display instead of sleeping.
- Home Assistant must be in the same network, or the broadcast address in the script must point to the Mac's network.

### Everything is unavailable

- **The Mac is asleep.** That is intended. MQTT cannot wake a sleeping Mac; use Wake-on-LAN for that.
- **Nobody is logged in.** The service belongs to your user account and starts at login. After a restart it is offline until you log in.

### A command does nothing

- `Command rejected` in the log names the value that was expected.
- `Command ignored because it is retained` means the sender set the retain flag. The service ignores such commands because they would run again after every reconnect.
- *Shutdown* works like the Apple menu. An app with unsaved changes can hold it up. It also needs the Automation permission for *System Events*.
- *Display brightness* has to be turned on under *Security* in the settings. It works for the built-in display only, not for external monitors, and not while a MacBook's lid is closed. At `0` the display is dark, as with the brightness keys. With *Automatically adjust brightness* turned on in System Settings, macOS keeps changing the value with the light in the room.
- *App* shows the app only after you unlock the Mac. See [Opening an app on a locked Mac](#opening-an-app-on-a-locked-mac).
- A shortcut runs in your user account. If *Last shortcut* says *Failed*, run it once in the Shortcuts app: it may miss a permission or wait for an unlocked Mac.
- *Volume* has no effect on outputs without a software volume control, such as many HDMI and DisplayPort monitors.

### Camera snapshots do not arrive

The log names the reason, for example missing permission or no camera. Check *System Settings → Privacy & Security → Camera*. The camera of a closed MacBook cannot take pictures. After an update macOS may ask for the permission again, see [Updates](#updates).

### Screenshots do not arrive

*Last screenshot* gives the reason, and the log more detail.

- *Not allowed*: turn on Mac2MQTT-HA under *System Settings → Privacy & Security → Screen & System Audio Recording* (*Screen Recording* on macOS 14). *Security* in the settings shows a tick when it is allowed.
- *Failed*: look at the Mac, macOS may be asking whether the app may continue to record the screen. If you moved the app, open it once.
- *Locked* or *Display off*: unlock the Mac or turn the display on. Pictures of the lock screen are never taken.
- *No window*: the app in front has no window, or no app you ticked under *Screenshot* has one on the main display.
- Nothing happens when you press the button twice in a row: there is at most one picture every 5 seconds.

### The camera stream shows no picture

- Check that the *Camera stream* switch is on; it is off after every restart and wake.
- In Generic Camera, *Authentication* must be **digest** and *RTSP transport protocol* **TCP**.
- If you set *Allowed clients*, Home Assistant's address must be in it. The log names refused clients and wrong passwords.
- The log also says when the camera has no permission, is not connected, or the port is taken by another program, for example a second installation of this app.

### Notifications do not appear

Open the app once and allow notifications. If they arrive only in Notification Center, check for an active Focus and the notification style in System Settings. If they are turned off, the log says so. If a dialog appears instead, the app has not been allowed to send notifications yet, or the service cannot find it. Open it once from *Applications*.

### Lock screen does nothing

*Lock screen* locks the Mac like *Lock Screen* in the Apple menu. Unlocking from Home Assistant is not possible on purpose, because it needs your password on the Mac. To do this, the service uses a function of macOS that Apple does not document. The Apple menu uses the same one. If a future macOS version removes it, the service presses ⌃⌘Q instead, which needs *Accessibility* for Mac2MQTT-HA under *System Settings → Privacy & Security*. The log says when that happens and when the permission is missing.

### Wrong or missing media information

Since macOS 15.4, only Apple's own programs can read what is playing. The service therefore loads a small helper library into the system's `/usr/bin/perl`. The log should say `Now Playing: helper started`. Without the helper, the service can only tell whether something is playing. A future macOS version may close this path.

Browsers report the title of a video as well. If you do not want that in your history, disable the media sensors in Home Assistant, or turn off *Media* under *Security* in the settings.

## Reporting a problem or an idea

Please read this README and the Troubleshooting section first, make sure you use the latest version, and look at the log. Then open an [issue](https://github.com/djiwondee/mac2mqtt-ha/issues/new/choose): the forms ask for the app and macOS versions, the processor (Apple silicon or Intel), the broker and a log excerpt. Never post passwords. Security problems go to a [private report](https://github.com/djiwondee/mac2mqtt-ha/security/advisories/new) instead.

## License and credits

MIT, see [LICENSE](LICENSE).

Mac2MQTT-HA is based on [mac2mqtt](https://github.com/dr-apple/mac2mqtt) by dr-apple, a Swift version of the original [mac2mqtt](https://github.com/bessarabov/mac2mqtt) by Ivan Bessarabov.
