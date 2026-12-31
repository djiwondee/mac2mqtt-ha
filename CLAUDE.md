# Mac2MQTT for Home Assistant (Mac2MQTT-HA)

A macOS app with a background service: it reports the state of the Mac to an MQTT broker and runs MQTT commands on the Mac. Home Assistant connects through its **standard MQTT integration with discovery**. There is deliberately no custom Home Assistant integration and no HACS component.

Independent fork of `dr-apple/mac2mqtt` (Swift, MIT). The license notice and the original author's credit stay in the repository.

## Principles

Every change is measured against these, in this order of weight:

1. **Security first.** MQTT gives other machines read and write access to the Mac. Validate every incoming payload strictly, run only commands from the fixed whitelist, never execute arbitrary shell commands from MQTT, reject retained commands, keep secrets in the keychain, support TLS and authentication, and keep new features (such as the camera) off by default.
2. **Efficiency and a light footprint.** Every feature has to justify its cost. The app and the background service use as little CPU, memory, energy and network traffic as possible: events instead of polling, nothing running while nobody needs it, no helper programs such as ffmpeg, expensive work in short-lived processes, and no more MQTT messages than necessary.
3. **Use macOS, do not rebuild it.** Where macOS already offers a service, framework or resource (notifications, keychain, launchd, AVFoundation, VideoToolbox, CoreAudio, IOKit, …), use it instead of reimplementing the function.
4. **Languages.** The app is offered in English by default, with a German translation. Every text people see exists in both languages.

## Language

- **The development language is English.** Code, comments, commit messages, CHANGELOG, README, issues, pull requests and this file are written in English.
- The app's user interface is bilingual, English and German (`Localization/*.lproj/Localizable.strings`, the key is the English text).
- `LocalizationTests` fail when a text in the app has no German translation, a translation is no longer used, or placeholders differ. Texts that stay as they are go into `notTranslated`. Use the words macOS uses ("Batterie", "Mitteilungen", "Kurzbefehle").
- Older code still has German comments. Translate them to English when you touch that code.

## Names

- Names on the Mac (decided by the user, v2.2.0): what people see is `Mac2MQTT-HA` (app) and `Mac2MQTT-HA Service` (the installed service file, shown in Login Items and Activity Monitor, because without a Developer ID macOS shows the file name). Technical names are lowercase: `mac2mqtt-ha` (app program), `mac2mqtt-had` (service program, log tag, lock file). The bundle keeps links `mac2mqtt-ui` and `mac2mqttd` for the updater of 2.1 and earlier; they can go once nobody runs 2.1 any more. Deliberately unchanged: MQTT base topic `mac2mqtt`, `mac2mqtt.yaml`, Bonjour type `_mac2mqtt-wake._udp` (15-character limit), Swift module names.
- File, bundle and service name: `Mac2MQTT-HA`, bundle ID `io.github.djiwondee.mac2mqtt-ha`, LaunchAgent `io.github.djiwondee.mac2mqtt-ha.daemon` (see `Sources/Mac2MQTTCore/AppIdentity.swift`; `build-app.sh` checks that they match).
- **Icon** (`IconMotif.swift`, wish of the user, 2026-12-28): a curved branch with four nodes on the laptop instead of the house, drawn by us, white like the laptop. The installed service gets the icon with every new version, because its file is replaced then; a build with the same version and an unchanged service keeps the old icon.
- Wherever people read the name (About, update notification and dialogs, release titles, README heading): **"Mac2MQTT for Home Assistant"** / German **"Mac2MQTT für Home Assistant"**. The Quit menu item keeps the short name.

## Architecture

| Part | Location | Job |
|---|---|---|
| Service `mac2mqtt-had` | `Sources/Mac2MQTTDaemon` | runs as a launchd LaunchAgent, keeps the MQTT connection (CocoaMQTT), publishes states, runs commands |
| Menu bar app `mac2mqtt-ha` | `Sources/Mac2MQTTControl` | settings (SwiftUI, in the style of System Settings), connection status, start at login, installs and updates the service, updater |
| Core | `Sources/Mac2MQTTCore` | testable logic without system access: configuration (YAML), discovery, command parser, versions, release selection, log rotation |
| Keychain | `Sources/Mac2MQTTKeychain` | MQTT password in the login keychain, never in plain text |
| Now Playing | `Sources/Mac2MQTTNowPlaying` | dynamic library for media information |
| Version plugin | `Plugins/VersionPlugin` | passes `VERSION` on to the app, the service and Home Assistant |

Principles:

- **Discovery:** one retained device discovery message per Mac at `homeassistant/device/<id>/config` (not one per entity), sent at start and after every reconnect. Entity names in the Mac's language (de/en), fixed when the settings are saved. Old entity IDs do not have to be preserved.
- **Client ID** (`ClientID`): always the same per Mac, user and service label, 23 letters and digits, with a clean session. Measured with a test broker: CocoaMQTT sends nothing again from an earlier connection. Mosquitto sends the last will of a connection it replaces before it accepts the new one; if a broker did it later, the next sign of life (60 s) corrects it. `OldClientFiles` removes the empty files of the former random IDs, only `mac2mqtt-had`: the original app uses `mac2mqttd` as well.
- **Availability:** last will and `status/alive`; a clean "offline" is sent before sleep and shutdown.
- **Commands:** a fixed whitelist with strict payload validation in `Command.swift`; retained commands are rejected. No arbitrary shell execution over MQTT. Apps only from the fixed list in the configuration (`select`). Every action is logged and its state reported back.
- **What is turned on:** `Features` describes it once for discovery and the command parser. Entities whose keys come from a list (`Discovery.variableComponents`) are remembered in `entities.json`, so that they can be removed from Home Assistant when they leave the list. The fixtures in `Tests/Fixtures` hold the discovery messages of v2.4.0: existing entities must not change by accident.
- **Apps:** `apps` (may be started: name, bundle ID or path) and `appMonitor` (bundle IDs, empty by default) stay two lists in the file; the settings merge them into one table over the bundle ID (`AppEntry`). The monitor follows KVO on `NSWorkspace.runningApplications` and the activation notification. Apps that are not monitored are never named, neither in MQTT nor in the log. Apps are added by hand with the file picker; no list of all installed apps (decided by the user, 2026-12-28). Entity names come from `AppName`, because `FileManager.displayName` ignores the language in the service.
- **Bringing an app to the front** takes `open` and then `activate` (`launchOrActivateApp`). Measured under launchd on macOS 15.8.5: `activate` alone shows no minimised or closed window, `open` alone often leaves the app in the background.
- **Time Machine** (`timeMachine.enabled`, off by default, unsupported feature): `tmutil status -X`, without Full Disk Access; phases and fields as recorded in `Tests/Fixtures/tmutil-status.json`. A start is noticed through FSEvents on `/Library/Preferences/com.apple.TimeMachine.plist` (all three starts in a test on macOS 15.8.5, within 5 seconds; the file is not read), checked every 10 minutes to be safe, every 30 s during a backup. Progress is that of the whole bar, as in System Settings: `FractionOfProgressBar` is the share of the current phase. The remaining time is macOS's estimate and jumps a lot; it stays, disabled by default, and the README explains why the values differ (wish of the user, 2026-12-28). The entities exist only if `tmutil destinationinfo` names a disk. "Last backup run ended" must never claim success.
- **Shortcuts** (`shortcuts`: id, name, input; empty by default): `/usr/bin/shortcuts` with an argument list, a text only on the standard input (`--input-path -`). Only the UUID decides what runs. A button per shortcut, a notify entity with text (another key, because the platform differs), `command/shortcut/<id>`. `ShortcutRunner` runs one at a time on its own queue, at most 5 wait, 10 minutes each, cancelled on sleep and exit. Output goes to /dev/null, texts never to the log or the broker. Names are read once at service start (`list` takes 0.03 s and works under launchd). Never use the names of the user's shortcuts in commits, tests or reports. Decided in the plan: no output on the broker, no files as input, no free names, no job IDs.
- **Screenshot** (`screenshot.enabled`, off by default): only the app has the Screen Recording permission. The service starts it with `open -n -g -j … --screenshot <socket>`; as a child process it would count as the service and have no permission (measured on macOS 15.8.5). The picture comes back through a socket in a new 0700 folder (`LocalSocket`), never as a file. Before it takes a picture, the app checks that its partner runs the service program from its own bundle (cdhash through the audit token) and is the process launchd runs as the service. A token in the arguments would be visible to every program. For the same reason the app is signed with the hardened runtime: without it, `open --env DYLD_INSERT_LIBRARIES=…` loaded foreign code into it. A program that runs as the same user and changes the LaunchAgent itself is not kept out. The capture area (`screenshot.area`: `screen`, `frontApp`, `allowedApps`, wish of the user, 2026-12-30) is set on the Mac only; an unknown value refuses, and nothing ever falls back to the whole screen. The request goes through the socket, because arguments can be set by any program. `allowedApps` uses `screenshot.apps` (bundle IDs, own tick, off by default). Measured on macOS 15.8.5 with test windows: embedded web pages and open dialogs count as the app that shows them, covered windows are complete, the rest is black; for a window with an attached dialog only the dialog is taken (`includeChildWindows = false`, otherwise macOS squeezes both into the size of the dialog). 1920 px, JPEG 0.8, at most 1.5 MB (Mosquitto 2.1 and later disconnects above 2,000,000 bytes per packet), refused while locked, with the display off or another user at the console, checked before and after. At most one picture every 5 s. Permission is asked in a new process (`--screenshot-permission`).
- **macOS updates** (`softwareUpdates.enabled`, off by default): `softwareupdate --list --no-scan` at start and every 12 hours. Output that is not understood is never "up to date": Home Assistant cannot forget a version, so the update entity then becomes unavailable through `status/updates_known`. Install only opens Software Update. `softwareUpdates.simulate` pretends an update, in betas only.
- **External tools** run through `ToolRunner` (time limit, English, no shell). It reads on threads of its own: on the shared queues it hung when they were busy.
- **App on a locked Mac:** it starts at once, and the last one chosen comes to the front after unlocking, within 10 minutes (`PendingApp`). The service does not turn the display on.
- **Events instead of polling:** volume, battery, display, lock, network and so on come from macOS notifications (`SystemEvents.swift`, CoreAudio listeners, IOKit power). Timers only where there are no events.
- **Camera:** snapshots are taken in a short-lived second process (`--snapshot`), off by default, the picture is not retained, iPhone (Continuity) cameras are never used. The camera usage description is linked into the service binary (`Package.swift`). The live stream runs in a second helper process (`--stream`, see Open items); the service gets the settings and password to it through a pipe, never as arguments.
- **Functions not documented by Apple** (decided by the user, 2026-12-22): called "Unsupported features" / "Funktionen ohne Gewähr" in the README and in the app under Security, with the note that using them is at your own risk. Brightness (`DisplayBrightness.swift`, DisplayServices) has a switch, `display.brightness`, off by default. Time Machine has its switch under System. Lock screen (`lock.enabled`) and media (`media.enabled`) are on by default. Every feature listed there needs a switch that really turns it off, including its entities and commands.
- **Permissions:** the service checks its own macOS permissions without asking and writes them to `permissions.json`; the app shows them under Security. The camera is checked in a short-lived helper (`--camera-status`), only while it is enabled: the running service kept reporting the state from before the user's answer (`CameraPermissionCheck`). Local network: proven by a connection to a local broker; after a loss one `NWConnection` in the service itself looks for macOS's `localNetworkDenied`, anything else shows no mark (`LocalNetworkCheck`, `LocalNetworkProbe`).
- **Updater:** checks the fork's GitHub releases (falls back to the release feed when GitHub's API limit returns 403), picks the ARM or Intel zip, installs after confirmation and only if the signature check passes (see Signing); the app restarts and updates the service.
- **Signing** (decided by the user, 2026-12-23): app, service and Now Playing library are signed with the project's own self-signed certificate "Mac2MQTT-HA Code Signing", without trust settings and without an Apple account. The updater accepts only an app with bundle ID and a certificate pinned in `UpdateSignature.swift`, checked right after unpacking, also when the running app is signed ad hoc. The list can hold several fingerprints: to change the certificate, first release a version that lists both and is still signed with the old one. If the key is lost, installed copies cannot update themselves any more.
- **Blueprints:** only where discovery entities are not enough (`blueprints/script/wake_mac.yaml` for Wake-on-LAN).
- **Network wake:** optional UDP listener (`wake.enabled`, port 40009) for Macs whose Wi-Fi card ignores a magic packet; Apple silicon on AC keeps Wi-Fi and the service running in sleep. Strict packet check against the reported MAC, local network only, at most one wake per 10 s (not tied to the sleep flag: a DarkWake already counts as awake); wakes with IOPMAssertionDeclareUserActivity. Announced via Bonjour (`_mac2mqtt-wake._udp`) for sleep proxies (untested). Tested by hand on an M-series MacBook. A sleep proxy is not involved for Apple silicon.

Installed files: `~/Library/Application Support/Mac2MQTT-HA/`, `~/Library/LaunchAgents/io.github.djiwondee.mac2mqtt-ha.daemon.plist`, log `~/Library/Logs/mac2mqtt-ha.log`.

## Build and test

```bash
swift build
./run-tests.sh      # swift test, also with the Command Line Tools only
./build-app.sh      # both apps in dist/AppleSilicon and dist/Intel, named after VERSION (Mac2MQTT-HA-beta.1.app), no zips
./build-app.sh --release   # as the GitHub workflow does: Mac2MQTT-HA.app and the zips; needs the certificate
./scripts/verify-signature.sh <app>   # checks an app against the pinned certificate
```

`scripts/create-signing-certificate.sh` created the certificate once (2026-12-23) and refuses to replace it. Key, `.p12` backup and certificate are in `~/Library/Application Support/Mac2MQTT-HA-Signing/`, the two passwords in the login keychain under "Mac2MQTT-HA Code Signing". Never print, log or commit them. `scripts/import-signing-certificate.sh <signing.p12>` sets all of this up again from the `.p12` (the user keeps it with its password in 1Password), on a new Mac or after the folder was lost; both scripts share `signing-setup.sh`. The folder exists only on the developer's Mac and must stay when cleaning up `~/Library`. Test changes to them only in a copy with another `NAME` and `FOLDER`. On a Mac without the certificate, test builds are signed ad hoc. `build-app.sh` gives `codesign` a `HOME` of its own, so the user's keychain search list never changes.

**Files in `~/Library`** (checked 2026-12-28): the support folder follows Apple's rules except that the service and the library are copied there instead of running inside the app (`SMAppService`). Changing that is a project of its own, because it affects updates and maybe permissions.

**Careful:** every `mac2mqtt-ha` build you start copies its service into the real installation and restarts it. For end-to-end tests, change `AppIdentity.current` in a copy without `.build`, and check with `strings` that the binaries carry the test name before you start them.

## Rules

- **Push only after the user's explicit go-ahead.** Remote `origin` = `djiwondee/mac2mqtt-ha`. **Never push to `upstream` (dr-apple).**
- Commits use the GitHub noreply address (set as `user.email` in the repository).
- The release workflow only creates **drafts**; the user publishes releases by hand on GitHub.
- No draft without passed tests (decided by the user, 2026-12-23): `tests.yml` runs after every push to `main`, `release-draft.yml` starts when it has finished, and `tests-passed.sh` checks the result for the same commit, also for runs started by hand.
- GitHub Actions use only the Intel runner `macos-15-intel` (decided by the user, 2026-12-24, because Apple silicon runners are hardly ever free); the app for Apple silicon is built there too. When no Intel runner is free for 15 minutes, GitHub fails the run without running a test; `tests-retry.yml` then starts the tests on `main` again (decided by the user, 2026-12-24), up to 20 attempts. It does not restart failed tests or the release draft.
- Add tests (above all for discovery payloads, the command parser and core logic).
- Release notes (`.github/release-footer.md`) do not mention the original (decided by the user, 2026-12-22); the credit stays in LICENSE and README.
- Write `CHANGELOG.md` for people who use the app, not for developers; one section `## <VERSION>` per version.
- `README.md` is a short start page (decided by the user, 2026-12-31): what the app does, quickstart, security, links. Details go into the pages in `docs/`, each fact in one place. Keep the README headings *Quickstart*, *Troubleshooting* and *License and credits*: the app, the release notes and the issue forms link to them.
- README and `docs/` are English only, without videos, and without a direct comparison with the original. Their screenshots (`<img>` tags with `github.com/user-attachments` URLs, added by the user on GitHub; the settings sections are in `docs/settings.md`, the overview also in the README) stay exactly where they are on every edit. Replace or move one only when the screen it shows changes or a new feature changes that part of the page, and ask the user for a new screenshot then.
- Put open decisions to the user before implementing them.

## Branches

- Work happens on branches, separated by kind: `feature/<short-name>` for new features and rework, `fix/<short-name>` for bug fixes. One topic per branch.
- `main` holds what is released or about to be released. Branches are merged into `main` only with the user's go-ahead, because every push to `main` updates a release draft.

## Versions

From the version after 2.1 on (decided by the user on 2026-12-22): [Semantic Versioning](https://semver.org) with GitHub's tag suggestions, and the same text in `VERSION`, in the tag and in the `CHANGELOG.md` heading.

- Versions are `vMAJOR.MINOR.PATCH`, always with three numbers and a leading `v` (`v2.2.0`, `v2.2.1`).
- `PATCH` releases contain **fixes only** (`v2.2.1`).
- `MINOR` releases bring **new small features, rework and refactoring** (`v2.2.0`).
- `MAJOR` releases bring **new large and small features, rework and refactoring**.
- Pre-releases append `-beta.N`, starting at 1 (`v2.2.0-beta.1`, `v2.2.0-beta.2`); the final release has none. `-alpha.N` is possible before betas.
- The first version in this scheme is `v2.2.0` (decided by the user; v2.1.1 was skipped): icon with laptop proportions, SemVer, service renamed, settings open when the app is opened. A new major line starts at `vX.0.0` (next: `v3.0.0`).
- Released versions up to 2.1 keep their old names (`1.1`, `2.1b2`, `2.1`). The updater orders old and new names correctly (`ReleaseTests.semanticVersionTagsFollowTheOldOnes`), and the app bundle gets only the numbers (`2.2.0`).

## Release process

1. Set the version only in `VERSION`.
2. Add a section `## <VERSION>` to `CHANGELOG.md`. A final release automatically collects the sections of its betas (`.github/scripts/release-notes.py`).
3. After the go-ahead, merge into `main` and push. Once the tests have passed, `release-draft.yml` first checks on Linux whether a draft is needed (not if `VERSION` is already published). It tests, compiles, imports the signing key into a temporary keychain (`.github/scripts/sign-and-package.sh`, secrets `MAC2MQTT_HA_SIGNING_P12` and `MAC2MQTT_HA_SIGNING_P12_PASSWORD` of the environment `release`; the build fails without them), signs and checks both variants and keeps a release draft titled "Mac2MQTT for Home Assistant <VERSION>" up to date (betas as pre-releases, footer from `.github/release-footer.md`).
4. The user publishes the draft by hand. After that, the workflow leaves the release alone until `VERSION` changes.

## Open items (as of 2026-12-30)

- **v2.2.0** (decided by the user, 2026-12-22) is the stable release after v2.2.0-beta.1 to beta.3: settings open when the app is opened, update progress window, release notes link in About, Open Log, laptop icon, service renamed to Mac2MQTT-HA Service, SemVer. Published on 2026-12-22.
- **v2.3.0** (decided by the user, 2026-12-22: final, without a published beta) is published: display brightness, unsupported features listed with a switch each, sleeping MacBook no longer shown as online.
- **Brightness after Display wake:** seen by the user on the MacBook Pro (macOS Golden Gate), not on the iMac (Sequoia); the log showed 75 % before sleep and 65 % after Display wake, why macOS does that is not known. v2.3.0 raises it back (confirmed by the user on the MacBook) and logs one line when it had to.
- **Camera stream** (decided by the user): helper process `mac2mqtt-had --stream` with its own RTSP server (Network.framework, TCP interleaved only, Digest auth, at most 2 clients), H.264 from VideoToolbox, AVFoundation capture only while a client plays, stopped 10 s after the last one. Two steps: `camera.stream.enabled` in the settings and the `camera_stream` switch in HA, which is always off after restart and wake. Separate stream password in the keychain (account `camera-stream`), optional allowed clients, no sound. HA adds the video once by hand through Generic Camera (digest, TCP). Tested live on the Intel iMac and in HA by the user; ARM not measured yet. Ideas for later: RTSPS.
- **Issue tracker:** enabled on GitHub with issue forms (`.github/ISSUE_TEMPLATE`), area and platform labels, and private vulnerability reporting.
- **Siri:** postponed.
- **v2.4.0:** signing, the signature check for updates, and the camera and local network marks under Security. Beta 1 (built on the iMac) and beta 2 (the first one built and signed by GitHub) were published on 2026-12-23 and 2026-12-24. Observed by the user when updating from beta 1 to beta 2 through the app, on the Intel iMac (Sequoia) and the MacBook Pro (Golden Gate): the signature check passed, macOS asked for nothing, the camera stayed allowed. Do not promise it for every permission. The camera mark follows when the permission is turned off and on (confirmed by the user). Not tested: whether `LocalNetworkProbe` recognises a real block by macOS.
- **v2.5.0** was never published: GitHub had no runner for it, and the user decided on 2026-12-28 to put its changes into v2.6.0. The same happened to v2.6.0 on the same day: skipped by the user in favour of v2.7.0, whose notes cover everything since v2.4.0.
- **v2.6.0:** the *Apps* section (*Apps & Shortcuts* since v2.7.0, wish of the user), monitored apps and *Active app*; the *System* section (place confirmed by the user) with macOS updates and Time Machine; an app chosen on a locked Mac comes to the front after unlocking. Tested by the user on both Macs with unpublished betas. Not tested yet: a real update from Apple, a failed backup, Time Machine on macOS 27. README screenshots: *Security* still shows the app list that moved to *Apps*, *Overview* lacks the new groups, and *Apps* and *System* have none; the user adds them.
- **v2.7.0:** shortcuts, fixed client ID, new icon; merged into `main` on 2026-12-28 with the go-ahead of the user. Tested by the user on the Intel iMac with beta 2: a shortcut that succeeds, one that fails, one with text, also with the Mac locked (macOS hides the text of the notification there). On the MacBook Pro (macOS 27, under MDM) the user cannot open the Shortcuts app, the reason is not known; the shortcuts synced through iCloud are listed there all the same, get their entities and run from Home Assistant. Beta 4 (fixed client ID, new icon) passed all tests of the user on 2026-12-28; the changes after it (update entities under Diagnostic, translations) are not tested by the user yet. Not tested: whether the UUID survives renaming, whether ending the tool also stops the shortcut.
- **v2.8.0:** merged into `main` on 2026-12-30 with the go-ahead of the user, final without a published beta. Minimise and zoom stay greyed out in the settings window (Apple's guidelines, confirmed by the user). (Beta 3 was beta 2 plus the sidebar in four groups without titles, `SettingsPane.groups`, and the screenshot settings moved from *Security* to *Camera & Screenshot*, *Waking* from *Home Assistant* to *System*, wish of the user, 2026-12-30; beta 2 brought the capture area, and *Screen recording* moved to the macOS permissions, both wishes of the user; none of them was published) Screenshots: feasibility measured with the user on the Intel iMac (2026-12-29/30): 0.3 s and 0.1 s CPU per picture, 0.2 to 0.5 MB; locked or with a screen saver macOS does deliver a picture, with the display off there is none; the permission survives new builds with the same certificate. Beta 2 tested by the user on both Macs on 2026-12-30, also under MDM: all three capture areas work, no picture when the allowed app is minimised or the Mac is locked. Beta 3 (sidebar) looked at by the user on both Macs on the same day, fine. Not tested: a window on a second display, the repeated question of macOS.
- **macOS updates in Home Assistant** (decided by the user, 2026-12-28): Home Assistant shows them as an update entity; its install button only opens Software Update on the Mac, the user installs there.
- **Local Network switch turns itself on again** (seen by the user on the iMac, macOS 15.8.4, 2026-12-24): macOS has two entries with the signing identifier of the service, a denied one for the old file name `Mac2MQTT-HA` (up to 2.1) and an allowed one for `Mac2MQTT-HA Service`. Probably System Settings changes the old one; not proven. The service was never blocked, and nothing of ours writes there. Apple offers no way to remove such entries, so do not rename the service file again without need.
- **Release build without a runner:** `tests-retry.yml` restarts only the tests. When the release draft run gets no runner (as for v2.4.0-beta.2), it has to be started again by hand.
- **Apple signing and notarization:** missing; macOS still warns when a downloaded app is opened for the first time.
- **German code comments:** to be translated to English as code is touched.
