# Building and design

[← Back to the README](../README.md)

## Design principles

Mac2MQTT-HA started as a fork and became a project of its own. These are the ideas behind it:

- **Home Assistant does the discovering.** The service describes the Mac and all its entities in one MQTT discovery message. There is no custom integration to install, update or repair after a Home Assistant release.
- **As little work as possible.** The service runs all day, so it should not be noticeable. It reads the state directly from macOS instead of starting command line tools over and over, and publishes a value only when it changes.
- **macOS reports changes, the service does not poll.** The service does not ask every few seconds whether something has changed. It uses the system events macOS offers and gets told about it: volume and mute at once, the display after about a second, battery, power adapter and charging on every change, and media from the apps that report it. Changes therefore arrive sooner, and the processor wakes up less often, which also saves battery on a MacBook. Only media from apps that report nothing, such as a browser tab, are checked every 5 seconds, and once a minute the service sends a sign of life and compares all values in case a message got lost. There are no intervals to set.
- **macOS does what macOS is good at.** `launchd` starts the service at login and restarts it after a crash, the keychain holds the password, Notification Center shows the messages, and the log opens in your default log viewer. The app does not bring its own version of any of these.
- **The service does not need the app.** The menu bar app sets things up and shows the status. You can quit it, and the Mac stays connected.
- **One native build per processor.** Each Mac gets only the code it can run, which keeps the app small. On Apple silicon the app runs natively and does not depend on Rosetta, which Apple supports for Intel apps [only up to macOS 27](https://developer.apple.com/news/?id=w5ngl9k2).
- **A fixed set of commands.** MQTT can trigger only the actions listed under [MQTT topics](mqtt-topics.md), with strictly checked values. There is no command that runs a shell script, and apps and shortcuts can be started only if you put them on a list.
- **Honest availability.** The service signs off before the Mac sleeps or shuts down, and the broker does it if the connection breaks. Entities then become unavailable instead of showing old values.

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
