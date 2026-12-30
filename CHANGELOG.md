# Changes

Each section becomes the release notes of its version on GitHub. Write for people who use the app, not for developers: what is new, what changed, and what they have to do.

Headings use the version exactly as in `VERSION`, from v2.2.0 on with a leading `v` (`## v2.2.0-beta.1`). A final release such as v2.2.0 also collects the sections of its betas (v2.2.0-beta.1, v2.2.0-beta.2, ...), so its release notes list everything since the last final release. Its own section only needs what changed after the last beta, and can be left out if nothing did.

## v2.8.0

**New**
- **Screenshots:** Home Assistant can take a picture of the Mac's screen with the button *Take screenshot*. The picture appears in the image *Screenshot*, and *Last screenshot* says whether it worked. You choose whether it shows the entire screen, only the front window of the active app, or only the apps you allow under *Apps & Shortcuts*. Off until you turn it on under *Camera & Screenshot* and allow screen recording on the Mac. There is no picture while the Mac is locked or its display is off.
- The list under *Apps & Shortcuts* has a third tick, *Screenshot*, for the apps that may be in the picture with *Allowed apps only*.

**Changed**
- The sidebar of the settings is sorted into groups, and *Camera* is now called *Camera & Screenshot*. *Waking* has moved from *Home Assistant* to *System*.
- The app no longer lets other programs load their own code into it, so that they cannot use its permission to record the screen.

**Please note**
- Anyone with access to your MQTT broker can request a screenshot and see everything in it. The picture is not stored on the Mac or the broker.
- macOS asks from time to time whether the app may continue to record the screen. Screenshots can fail until you answer.

## v2.7.0

This version follows v2.4.0. It also contains everything planned for v2.5.0 and v2.6.0, which were not published.

**New**
- **Shortcuts:** Home Assistant can run shortcuts from the Shortcuts app. Each shortcut you allow gets a button, or with *Text input* a notify entity whose message the shortcut receives. *Last shortcut* shows whether the last run succeeded. Nothing can be run until you allow it under *Apps & Shortcuts*, where a search field helps you find a shortcut.
- **App monitor:** Home Assistant can show whether apps you choose are running. Each one gets its own entity, and *Active app* shows which of them is in front, for example to switch on a light during a video call. Nothing is monitored until you choose an app. Apps you did not choose are never named; *Active app* then says *Other*.
- **macOS updates:** an update entity that Home Assistant lists with its own updates, the number of pending updates, and a button to search for new ones. **Install** only opens Software Update on the Mac; you confirm the update there. On the page of the device, the update and the button are under *Diagnostic*. Off until you turn it on under *System*.
- **Time Machine:** whether a backup is running, its phase and progress, and when the last run ended. Off until you turn it on under *System*, and only on a Mac with a backup disk.
- Two new sections in the settings. *Apps & Shortcuts* has one list of apps with two ticks, *Start* for apps Home Assistant may open and *Monitor* for apps whose state it may see, and the list of shortcuts. *System* has the switches for macOS updates and Time Machine.

**Changed**
- New app icon and menu bar symbol: a white, curved branch with four nodes on the laptop instead of the yellow house.
- An app chosen in Home Assistant while the Mac is locked comes to the front as soon as you unlock the Mac, up to ten minutes later. The display is not turned on for that.
- The list of apps that may be started has moved from *Security* to *Apps & Shortcuts*. Your list and its order stay as they are.

**Fixed**
- Choosing an app in Home Assistant that is already running now brings it to the front with its window. Before, an app whose window was minimised or closed came to the front without one.
- When the connection to the broker breaks, the broker now recognises the Mac when it signs in again. Before, the Mac could briefly show as unavailable a little later although it was connected.
- The service no longer leaves an empty file in `~/Library/Preferences` at every start, and removes the ones it left there since v2.2.0.
- Notes about ignored settings of the camera stream are translated into German.

**Please note**
- A shortcut can run scripts and send data itself. Anyone who may write to your MQTT broker can run the shortcuts you allow. Run each shortcut once on the Mac first, so that macOS can ask for the permissions it needs.
- Anyone who can read your MQTT broker can see when the monitored apps are running and in front.
- *Time Machine* is an unsupported feature: it uses a command that Apple does not document and may stop working after a macOS update. The end of a run does not say whether the backup was successful.
- The backup values can be up to half a minute behind System Settings, and the remaining time is only a rough estimate by macOS. It is therefore disabled in Home Assistant until you turn it on. The README explains why.

## v2.4.0

**Please note**
- Later updates carry the same signature. In our tests with the betas, macOS then kept the permissions and did not ask again. It may still ask in some cases, for example after a macOS update.

## v2.4.0-beta.2

**Fixed**
- *Security* in the settings could keep showing the camera as not allowed yet, although you had allowed it and snapshots worked. The mark now follows the permission, also when you turn it off in System Settings.
- *Local network* under *Security* no longer stays marked as allowed just because a connection worked before. When the connection to the broker is lost, the service checks once whether macOS reports the local network as blocked. If macOS does not say so, there is no mark until the next connection.

## v2.4.0-beta.1

**New**
- The app and its service are now signed with this project's own certificate. Before it installs an update, the app checks that the download carries this certificate and was not changed afterwards. Otherwise it does not install it and says why.

**Please note**
- The check works from the update after this one on, because an update always runs with the version already installed.
- After this update, macOS may ask once more for permissions such as *Camera*, *Accessibility* or *Local network*, because the signature is new.
- The certificate is the project's own, not one from Apple. macOS still warns when you open a downloaded app for the first time, and tools such as Little Snitch may report a formally invalid code signature. Both are expected. *Opening the app the first time* in the README shows how to check that your copy is genuine.

## v2.3.0

**New**
- *Display brightness* in Home Assistant: a slider from 0 to 100 % for the built-in display of iMacs and MacBooks. It also follows changes made on the Mac, by the brightness keys or by automatic brightness. It is off until you turn it on under *Security* in the settings, because it uses a macOS function that Apple does not document. External monitors are not included.
- With *Display brightness* turned on, *Display wake* from Home Assistant brings back the brightness from before the display went off, if the display is darker afterwards. The log then has a line with both values.
- *Unsupported features* is a new section under *Security*, for *Display brightness*, *Lock screen* and *Media*. They use ways that Apple does not officially support and may stop working or behave differently after a macOS update. Use them at your own risk. The README lists what each one depends on.
- *Lock screen* and *Media* can now be turned off there. What is off disappears from Home Assistant, and the service rejects its commands. Without *Media*, *Say* no longer pauses music that is playing.

**After the update**
- *Lock screen* and *Media* stay on, so nothing changes for you. *Display brightness* is off until you turn it on.

**Fixed**
- A MacBook no longer shows as online in Home Assistant shortly after it went to sleep, although it was still sleeping. The *Wake a Mac* script then took it for awake and did not wake it.

## v2.2.0-beta.3

**New**
- Installing an update shows a small window with the download progress, then the check and the install. The download can be cancelled, and if the update fails, the window says why and can try again. You see the window from the update after this one on, because an update always runs with the version already installed.
- *About* in the settings has a link to the release notes of all versions.

## v2.2.0-beta.2

**Fixed**
- *Security* in the settings shows a change to *Notifications* in System Settings as soon as you come back to the window. Before, it showed it only after the app was restarted.

## v2.2.0-beta.1

**New**
- Opening the app opens its settings right away, with *Overview* while the service runs and with *Connection* when it does not. Before, the app only appeared in the menu bar. As a login item or after an update it still starts quietly.

**Changed**
- The menu item *Log* is now called *Open Log* (German: *Protokoll öffnen*).
- The app icon and the menu bar symbol show the laptop with its real proportions: a wider screen with a smaller house.
- The service is called *Mac2MQTT-HA Service* in *Login Items* and Activity Monitor, so it is no longer mixed up with the app. The app switches the installed service over by itself after the update. macOS may ask again for permissions such as *Camera* or *Local network*.
- Version numbers follow Semantic Versioning from now on, with a leading `v`, such as v2.2.0, and betas such as v2.2.0-beta.1. Updates from earlier versions work as before.

## 2.1

**Changed**
- The *Wake a Mac* blueprint turns the display on after waking unless you choose otherwise. *Turn off* and *Leave it as is* have to be chosen explicitly, and the dialog when you run the script uses the same names. Import the blueprint again to get this.
- The README shows how to put a wake button on the Mac's device in Home Assistant, with an example for camera snapshots, and has screenshots of the settings.

**Please note**
- After the update, macOS may ask again for some permissions, such as *Local network*, *Camera* or *Accessibility*. The app is not signed with an Apple developer certificate, so macOS treats each version as a new program. See *Updates* in the README.

## 2.1b2

**New**
- *Include beta versions* under *About* decides whether update checks offer betas. Until you change it, betas are offered only while a beta is installed, as before.

**Changed**
- The update dialog shows the release notes formatted, with headings, lists and links, and in full instead of shortened.
- The README explains how to open the downloaded app the first time, since macOS blocks apps that are not notarized.

## 2.1b

**New**
- Wake over the network: wakes a MacBook with Wi-Fi only, which ignores a classic magic packet. Turn it on under *Home Assistant → Waking* in the settings; the service then accepts a magic packet for this Mac on a UDP port while the Mac sleeps. Off by default. See *Waking the Mac from sleep* in the README.
- Camera stream: the Mac's camera as live video in Home Assistant, for example for an alarm system. Allow it under *Camera* in the settings, add it once in Home Assistant with *Generic Camera*, and switch it on with the new *Camera stream* switch. It is off by default, always off after a restart or wake, protected by its own password, and the camera only runs while someone watches. While it runs, the Mac does not fall asleep on its own; the display can still turn off. See *Camera stream* in the README.
- Choose which camera is used for snapshots and the stream, if more than one is connected.
- *Camera* has its own section in the settings.
- *Security* in the settings shows which macOS permissions the service has.
- *About* in the settings links to the issue tracker.

**Fixed**
- After Wake-on-LAN the Mac stayed dark: a magic packet wakes it only in the background, and the service connected only after a full wake. It now connects during such a wake, so that Home Assistant can turn on the display. Timed maintenance wakes and the short wakes a MacBook makes for Wi-Fi traffic are left alone, so a sleeping Mac does not show up as online.

**Changed**
- Update notifications and dialogs call the app by its full name, *Mac2MQTT for Home Assistant*.
- The *Wake a Mac* blueprint also uses *Wake over the network*, sends the magic packets again every 15 seconds until the Mac is online, starts over when you run it again, and tells you with a notification in Home Assistant if the Mac did not wake. After waking it can turn the display on, turn it off (for example for camera snapshots) or leave it; each run can choose with `display`. Import the blueprint again to get this, and set the new entities in your script.

## 1.1

**Changed**
- The connection to the broker uses a newer version of the MQTT library, with fixes for reconnecting.

- Update checks and installs appear in the log, so you can see when a new version was found and whether the update worked.

**Fixed**
- The update check no longer fails with "GitHub responded with status 403". GitHub allows only 60 checks per hour from one network address, which several Macs or iCloud Private Relay can use up. The app then reads GitHub's release feed instead, which has no such limit.

**Please note**
- After an update, macOS may ask again for some permissions, such as *Local network* or *Camera*. The app is not signed with an Apple developer certificate, so macOS treats each version as a new program. See *Updates* in the README.

## 1.1b

**New**
- **Settings in the style of System Settings.** A sidebar leads to Overview, Connection, Home Assistant, Security and About. Connection, Home Assistant and security settings are now kept apart.
- **Overview.** It shows this Mac and every entity it creates in Home Assistant, grouped like a dashboard: status, sound, display, media, power, notifications, camera and network. It changes as you edit.
- **Permissions at a glance.** The Security section lists the macOS permissions the app may need, with a button to each in System Settings.
- **Hide the menu bar symbol** if you like. The service keeps running; open the app from Applications to reach the settings.
- **First start.** The settings open by themselves, starting with the connection to the broker.
- **Open Log** appears next to the status when the connection fails.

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
