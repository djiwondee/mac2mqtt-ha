# Changes

Each section becomes the release notes of its version on GitHub. Write for people who use the app, not for developers: what is new, what changed, and what they have to do.

## 1.1b

**New**
- **Settings in the style of System Settings.** A sidebar leads to Overview, Connection, Home Assistant, Security and About. Connection, Home Assistant and security settings are now kept apart.
- **Overview.** It shows this Mac and every entity it creates in Home Assistant, grouped like a dashboard: status, sound, display, media, power, notifications, camera and network. It changes as you edit, before you save.
- **Permissions at a glance.** The Security section lists the macOS permissions the app may need, with a button to each in System Settings.
- **Hide the menu bar symbol** if you like. The service keeps running; open the app from Applications to reach the settings.

**Changed**
- Changes in the settings apply right away, as in System Settings. There is no Save or Cancel button any more.
- A new version is announced with a notification instead of a window that interrupts your work. The update window shows short release notes.
- The log shows the settings the service uses each time it starts (without the password), which helps finding errors.
- The menu follows Apple's guidelines: *Settings…* and *Quit* keep their usual shortcuts, the others have none.

## 1.0b2

**New**
- **Wake the Mac from sleep.** The Mac now reports its MAC and IP address, and both stay visible in Home Assistant while it sleeps. A new script blueprint wakes it with Wake-on-LAN and then turns on the display. See *Waking the Mac from sleep* in the README.
- **Lock screen.** A new button locks the Mac like *Lock Screen* in the Apple menu. Unlocking still needs your password on the Mac.
- **Power adapter and Charging** on MacBooks show *Plugged in* or *Unplugged* and whether the battery is charging, in the language of your Home Assistant.

**Changed**
- macOS now tells the service when volume, display or battery change, instead of the service asking every few seconds. Changes arrive sooner, and a MacBook's battery lasts a little longer. The four poll intervals in the settings are gone because there is nothing left to set.

**Please note**
- The *Power source* sensor has been removed, because Home Assistant could only show raw values like `ac_power`. If an automation uses it, switch it to *Power adapter*.

## 1.0b

First public beta of Mac2MQTT-HA, a menu bar app with a background service that connects your Mac to Home Assistant over MQTT.

- The Mac appears in Home Assistant by itself through MQTT discovery, as one device with all its entities
- Control volume, display, media playback, notifications, speech and the apps on your own list
- Optional camera snapshots, turned off by default
- The password stays in the keychain, TLS is supported, and only a fixed set of commands is accepted
