# Troubleshooting

[← Back to the README](../README.md)

Start with the status in the menu and with **Open Log**. Every connection, every command and every rejected command has its own line there. Each start of the service also writes one line with the settings it uses (never the password, only whether one is set). Since the service restarts after every change in the settings, you can see there what changed and when. The app adds its update checks and installs to the same log, marked `Mac2MQTT-HA` instead of `mac2mqtt-had`: a new version found, a failed check, and whether an update worked or the old version was kept. The log is archived at 1000 KB, and five archives are kept.

## macOS does not open the app

The app is not notarized by Apple, so macOS blocks a downloaded copy the first time. See [Opening the app the first time](installation.md#opening-the-app-the-first-time).

## "No connection", although the broker is running

On macOS 15 and later the service needs permission for the local network. Without it, the log shows `No route to host` even though other programs reach the broker. Check *System Settings → Privacy & Security → Local Network*. macOS can ask again after an update, see [Updates](installation.md#updates).

On a Mac that ran version 2.1 or earlier, the *Local Network* switch for the service may turn itself on again after you turn it off. We saw this on one Mac. The service stayed connected there, so macOS did not block it. The likely reason is that macOS still keeps an entry for the service under its old file name.

With TLS, the usual cause is the certificate: entering the broker's IP address fails if the certificate is issued for its host name.

## Connected, but no device in Home Assistant

- The log should say `Discovery published to homeassistant/device/…`. If that line is missing, discovery is turned off.
- The broker user may lack permission to write to `homeassistant/#`. Many brokers drop such messages silently, so the service cannot notice.
- The discovery prefix may differ from the one in Home Assistant's MQTT options.

## The Mac appears twice or comes back after deleting

Another app or integration that announces the same Mac creates a second device, so keep only one of them.

A deleted device comes back because the service announces the Mac after every connect. Turn off **Announce this Mac to Home Assistant** in the settings first, then delete the device. If it still returns, delete the retained discovery topic on the broker; its name is in the log.

## Old entity IDs after changing the name or language

Home Assistant forms entity IDs once, when it first sees an entity, and keeps them so that automations do not break. Rename them in Home Assistant if you want to. After a change of `computerName`, the state topics under the old name also remain on the broker until you delete them.

## Wake-on-LAN does not wake the Mac

- *Wake for network access* must be on, on a MacBook for the power source it is using.
- The script waits only as long as set. Check the Mac's *Alive* sensor to see whether it came online at all.
- Test it only once the Mac is really asleep, when its *Alive* sensor shows it as unavailable or off. A packet sent while the Mac is still going to sleep is ignored.
- A MacBook with Wi-Fi only ignores a classic magic packet. Turn on *Wake over the network* for it, see [Waking the Mac from sleep](waking.md#waking-the-mac-from-sleep). If you can, use Ethernet.
- On battery, waking a MacBook is less reliable than on the power adapter, and only possible with *Wake for network access* set to *Always*.
- Home Assistant must be in the same network, or the broadcast address in the script must point to the Mac's network.

## Everything is unavailable

- **The Mac is asleep.** That is intended. MQTT cannot wake a sleeping Mac; use Wake-on-LAN for that.
- **Nobody is logged in.** The service belongs to your user account and starts at login. After a restart it is offline until you log in.

## A command does nothing

- `Command rejected` in the log names the value that was expected.
- `Command ignored because it is retained` means the sender set the retain flag. The service ignores such commands because they would run again after every reconnect.
- *Shutdown* works like the Apple menu. An app with unsaved changes can hold it up. It also needs the Automation permission for *System Events*.
- *Display brightness* has to be turned on under *Security* in the settings. It works for the built-in display only, not for external monitors, and not while a MacBook's lid is closed. At `0` the display is dark, as with the brightness keys. With *Automatically adjust brightness* turned on in System Settings, macOS keeps changing the value with the light in the room.
- *App* shows the app only after you unlock the Mac. See [Opening an app on a locked Mac](features.md#opening-an-app-on-a-locked-mac).
- A shortcut runs in your user account. If *Last shortcut* says *Failed*, run it once in the Shortcuts app: it may miss a permission or wait for an unlocked Mac.
- *Volume* has no effect on outputs without a software volume control, such as many HDMI and DisplayPort monitors.

## Camera snapshots do not arrive

The log names the reason, for example missing permission or no camera. Check *System Settings → Privacy & Security → Camera*. The camera of a closed MacBook cannot take pictures. After an update macOS may ask for the permission again, see [Updates](installation.md#updates).

## Screenshots do not arrive

*Last screenshot* gives the reason, and the log more detail.

- *Not allowed*: turn on Mac2MQTT-HA under *System Settings → Privacy & Security → Screen & System Audio Recording* (*Screen Recording* on macOS 14). *Security* in the settings shows a tick when it is allowed.
- *Failed*: look at the Mac, macOS may be asking whether the app may continue to record the screen. If you moved the app, open it once.
- *Locked* or *Display off*: unlock the Mac or turn the display on. Pictures of the lock screen are never taken.
- *No window*: the app in front has no window, or no app you ticked under *Screenshot* has one on the main display.
- Nothing happens when you press the button twice in a row: there is at most one picture every 5 seconds.

## The camera stream shows no picture

- Check that the *Camera stream* switch is on; it is off after every restart and wake.
- In Generic Camera, *Authentication* must be **digest** and *RTSP transport protocol* **TCP**.
- If you set *Allowed clients*, Home Assistant's address must be in it. The log names refused clients and wrong passwords.
- The log also says when the camera has no permission, is not connected, or the port is taken by another program, for example a second installation of this app.

## Notifications do not appear

Open the app once and allow notifications. If they arrive only in Notification Center, check for an active Focus and the notification style in System Settings. If they are turned off, the log says so. If a dialog appears instead, the app has not been allowed to send notifications yet, or the service cannot find it. Open it once from *Applications*.

## Lock screen does nothing

*Lock screen* locks the Mac like *Lock Screen* in the Apple menu. Unlocking from Home Assistant is not possible on purpose, because it needs your password on the Mac. To do this, the service uses a function of macOS that Apple does not document. The Apple menu uses the same one. If a future macOS version removes it, the service presses ⌃⌘Q instead, which needs *Accessibility* for Mac2MQTT-HA under *System Settings → Privacy & Security*. The log says when that happens and when the permission is missing.

## Wrong or missing media information

Since macOS 15.4, only Apple's own programs can read what is playing. The service therefore loads a small helper library into the system's `/usr/bin/perl`. The log should say `Now Playing: helper started`. Without the helper, the service can only tell whether something is playing. A future macOS version may close this path.

Browsers report the title of a video as well. If you do not want that in your history, disable the media sensors in Home Assistant, or turn off *Media* under *Security* in the settings.
