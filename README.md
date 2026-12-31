# Mac2MQTT for Home Assistant

[![Version](https://img.shields.io/github/v/release/djiwondee/mac2mqtt-ha?label=version)](https://github.com/djiwondee/mac2mqtt-ha/releases/latest)
[![License](https://img.shields.io/github/license/djiwondee/mac2mqtt-ha)](LICENSE)
[![Downloads](https://img.shields.io/github/downloads/djiwondee/mac2mqtt-ha/total)](https://github.com/djiwondee/mac2mqtt-ha/releases)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-blue)](#quickstart)
[![Tests](https://github.com/djiwondee/mac2mqtt-ha/actions/workflows/tests.yml/badge.svg?branch=main)](https://github.com/djiwondee/mac2mqtt-ha/actions/workflows/tests.yml)

A lightweight macOS menu bar app with a background service that connects your Mac to Home Assistant over MQTT. The Mac reports its state, and Home Assistant can control volume, display, media playback, notifications and more.

Home Assistant needs nothing but its standard [MQTT integration](https://www.home-assistant.io/integrations/mqtt/). The Mac shows up there by itself as one device with all its entities.

<img width="932" height="1130" alt="Screenshot 1 Overview" src="https://github.com/user-attachments/assets/2d6c2786-4780-48a6-a27c-400adbea7a79" />

This is an unofficial project. It is not affiliated with Apple or Home Assistant.

## Features

| Area | What Home Assistant gets | Default |
|---|---|---|
| Sound and media | volume, mute, what is playing, play and pause | on |
| Display and lock | display on or off, screen saver, lock screen | on |
| [Display brightness](docs/features.md#unsupported-features) | brightness of the built-in display | off |
| Power | sleep, shutdown, [battery and power adapter](docs/features.md#battery-and-power-adapter) | on |
| Messages | notifications on the Mac, and text read aloud | on |
| [Apps](docs/features.md#monitored-apps) | start apps, see which are running and which is in front | apps you choose |
| [Shortcuts](docs/features.md#shortcuts) | run shortcuts, also with a text, and see the result | shortcuts you choose |
| [macOS updates](docs/features.md#macos-updates) | available updates next to those of Home Assistant | off |
| [Time Machine](docs/features.md#time-machine) | whether a backup is running and how far it is | off |
| [Camera](docs/camera-and-screenshots.md) | snapshots and a live stream | off |
| [Screenshots](docs/camera-and-screenshots.md#screenshots) | a picture of the screen on request | off |
| [Waking](docs/waking.md) | wake a sleeping Mac with a script blueprint | needs setup |

All entities are listed under [Entities](docs/features.md#entities). Some features rely on functions of macOS that Apple does not document. They are marked as [unsupported features](docs/features.md#unsupported-features), and each has its own switch.

What people can do with it, for example:

- Lock every Mac and turn its display off when the last person leaves the house.
- Let the Mac announce that the washing machine is done.
- Switch on a light outside the office while a video call app is running.
- Charge a MacBook through a smart plug only between 20 and 80 %.

More under [Ideas and examples](docs/home-assistant.md).

## Quickstart

You need macOS 14 or later, an MQTT broker, and Home Assistant with the MQTT integration connected to that broker.

1. **Download** the file for your Mac from [Releases](https://github.com/djiwondee/mac2mqtt-ha/releases):
   - Apple silicon: `Mac2MQTT-HA-ARM.zip`
   - Intel: `Mac2MQTT-HA-Intel_x64.zip`
2. **Install.** Unpack it, move `Mac2MQTT-HA.app` to *Applications* and open it.
3. **Allow the app to open.** It is not notarized by Apple, so macOS blocks it the first time. Close the message with **Done**, choose **Open Anyway** under *System Settings → Privacy & Security*, and open the app again. [Details and signature check](docs/installation.md#opening-the-app-the-first-time)
4. **Connect.** The settings open by themselves. Under *Connection*, enter the broker's host, user and password, and under *Home Assistant* a name for this Mac.
5. **Start.** Close the window and let the app start the service. Allow what macOS asks for, above all *Local network* and *Notifications*. [All permissions](docs/installation.md#permissions)

The menu now shows *connected to …*, and the Mac appears in Home Assistant under *Settings → Devices & services → MQTT*.

If you used Mac2MQTT before, read [Coming from Mac2MQTT](docs/installation.md#coming-from-mac2mqtt) first. After that, the app looks for [updates](docs/installation.md#updates) by itself.

## Security and privacy

- MQTT can trigger only a fixed set of commands with strictly checked values. No command runs a shell script.
- Apps and shortcuts can be started only if you put them on a list. A shortcut can run scripts itself, so allow only those you trust.
- Camera, stream and screenshots are off until you allow them on the Mac.
- The passwords are in the macOS keychain, and the connection to the broker can use TLS.
- Anyone who can write to your broker can use what you have allowed. Protect it with a password, and use TLS if you do not trust the network.

## Documentation

| Page | What it covers |
|---|---|
| [Installation](docs/installation.md) | first start, permissions, updates, where files are, uninstalling |
| [Settings](docs/settings.md) | every section of the settings window, and the configuration file |
| [Features](docs/features.md) | all entities, apps, shortcuts, macOS updates, Time Machine, unsupported features |
| [Camera and screenshots](docs/camera-and-screenshots.md) | snapshots, live stream, pictures of the screen |
| [Waking the Mac](docs/waking.md) | Wake-on-LAN, Wi-Fi only MacBooks, the blueprint, a wake button |
| [Ideas and examples](docs/home-assistant.md) | automations and a dashboard to copy |
| [MQTT topics](docs/mqtt-topics.md) | all state and command topics |
| [Troubleshooting](docs/troubleshooting.md) | problems and their solutions |
| [Building and design](docs/development.md) | building from source, releases, design principles |

## Troubleshooting

Start with the status in the menu and with **Open Log**. The most common questions:

- [macOS does not open the app](docs/troubleshooting.md#macos-does-not-open-the-app)
- ["No connection", although the broker is running](docs/troubleshooting.md#no-connection-although-the-broker-is-running)
- [Connected, but no device in Home Assistant](docs/troubleshooting.md#connected-but-no-device-in-home-assistant)
- [Everything is unavailable](docs/troubleshooting.md#everything-is-unavailable)
- [A command does nothing](docs/troubleshooting.md#a-command-does-nothing)

All others are under [Troubleshooting](docs/troubleshooting.md).

## Reporting a problem or an idea

Please read the [Troubleshooting](docs/troubleshooting.md) page first, make sure you use the latest version, and look at the log. Then open an [issue](https://github.com/djiwondee/mac2mqtt-ha/issues/new/choose): the forms ask for the app and macOS versions, the processor (Apple silicon or Intel), the broker and a log excerpt. Never post passwords. Security problems go to a [private report](https://github.com/djiwondee/mac2mqtt-ha/security/advisories/new) instead.

## License and credits

MIT, see [LICENSE](LICENSE).

Mac2MQTT-HA is based on [mac2mqtt](https://github.com/dr-apple/mac2mqtt) by dr-apple, a Swift version of the original [mac2mqtt](https://github.com/bessarabov/mac2mqtt) by Ivan Bessarabov.
