# Features

[← Back to the README](../README.md)

## Entities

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

## Monitored apps

Home Assistant can show whether certain apps are running, for example to switch on a light while a video call app is open. Nothing is monitored until you tick *Monitor* for an app under *Apps & Shortcuts* in the settings.

- Each monitored app gets a binary sensor with its name, which is on while the app is running. An app that is open several times counts as running until the last one has quit.
- *Active app* holds the name of the monitored app in front. While any other app is in front, it says *Other* (*Andere* with German names). Apps you do not monitor are never named, neither in MQTT nor in the log.

The states are ordinary MQTT messages: whoever can read your broker sees when you use the monitored apps. macOS tells the service about every start, end and switch, so it does not poll, and no permission is needed.

When you stop monitoring an app, its entity disappears from Home Assistant.

## Opening an app on a locked Mac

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

## Shortcuts

Home Assistant can run shortcuts from Apple's Shortcuts app. Nothing can be run until you tick *Allow* for a shortcut under *Apps & Shortcuts* in the settings.

- Each allowed shortcut gets a button with its name.
- With *Text input* it gets a notify entity instead. The shortcut receives the message as its input, up to 2000 characters.
- *Last shortcut* is *Ready*, *Running*, *Succeeded*, *Failed* or *Cancelled*. Its attributes are the name of the shortcut, when it started and how many seconds it took. After a restart of the service it is *Ready* again.

**Before you allow a shortcut:** it can run scripts, change files and send data, and the service cannot check what it does. Anyone who may write to your MQTT broker can run the shortcuts you allow, and send any text to those with text input. Do not let a shortcut pass that text on to a script unchecked. Run each shortcut once on the Mac first, so that macOS can ask for the permissions it needs. A shortcut that asks a question waits until somebody answers it at the Mac.

One shortcut runs at a time, and up to five wait. The same one, with the same text, is not lined up twice. After ten minutes the service ends the run, as it does when the Mac goes to sleep; shortcuts that are waiting then are dropped. What a shortcut has already started in another app may go on.

The service publishes neither the output of a shortcut nor the text you send, and the log only has the length of the text. *Failed* means that macOS reported an error. To see which one, run the shortcut in the Shortcuts app.

The service tells shortcuts apart by their identifier, not by their name. A new name shows up in Home Assistant after the service has restarted. When you no longer allow a shortcut, its entity disappears from Home Assistant.

Shortcuts that iCloud syncs are available on each of your Macs. Allow them on every Mac that should run them; each one gets its own entities.

### Sending a text to a shortcut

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

## macOS updates

Home Assistant can show the updates macOS offers for this Mac. Turn it on under *System* in the settings; it is off by default.

- *macOS update* is an update entity, so Home Assistant lists it under *Settings* together with its own updates. On the page of the device it is under *Diagnostic*. It names the newest version of the macOS you have. A new major version, such as macOS 27 on a Mac with macOS 15, is only counted under *Pending updates*.
- **Install** installs nothing by itself. It opens Software Update on the Mac and shows a notification there. You look at the update and confirm it on the Mac.
- *Pending updates* is the number of all updates, including Safari and others. Their names are in the attribute `updates`.
- *Check for updates* makes macOS search at Apple, at most once a minute.

macOS searches for updates by itself, usually once a day. The service only asks for the result, after it starts and every 12 hours. If it does not understand the answer, *macOS update* becomes unavailable instead of claiming that the Mac is up to date.

## Time Machine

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

## Battery and power adapter

On a MacBook, *Power adapter* shows *Plugged in* or *Unplugged*, and *Charging* whether the battery is charging right now. Home Assistant shows these states in its own language. A MacBook can be plugged in and still not charge, for example when it is full or when macOS holds the battery at 80 % to protect it.

Up to version 1.0b there was a *Power source* sensor with values like `ac_power`. Home Assistant cannot translate such values, so the service now removes it. Automations that used it should use *Power adapter* instead.

## Unsupported features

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
