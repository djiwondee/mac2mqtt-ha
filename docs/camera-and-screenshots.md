# Camera and screenshots

[← Back to the README](../README.md)

All three are off until you allow them on the Mac.

## Camera snapshots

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

## Camera stream

The Mac can show its camera as a live video in Home Assistant, for example as part of an alarm system. The service then runs a small RTSP server in the local network. Picture only, no sound.

<img width="932" height="1090" alt="Screenshot 2026-12-22 at 08 20 22" src="https://github.com/user-attachments/assets/a1e90d24-74ce-416d-8256-762ce82de395" />

1. In the settings under *Camera & Screenshot*, choose the camera and turn on **Allow the live stream from Home Assistant**. A random password is created and kept in the keychain.
2. In Home Assistant, add the integration *Generic Camera* once: enter the **URL** from the settings as *Stream source*, the **user name** and **password** below it, set *Authentication* to **digest** and *RTSP transport protocol* to **TCP**. Leave *Still image URL* empty.
3. Switch the stream on with the *Camera stream* switch of the Mac's device. Home Assistant then shows the picture.

How it behaves:

- The switch is always off after the Mac restarts or wakes, and after the service restarts. It has to be switched on on purpose.
- Switching it on starts the server, not the camera. The camera only runs while a client receives the picture and stops 10 seconds after the last one. The green light is on while the camera runs. While it runs, the Mac does not go to sleep on its own; the display may still turn off and lock. Snapshots and the stream work with the display off and the screen locked.
- At most two clients at the same time. Only TCP is offered.
- The video is H.264, made by the Mac's hardware encoder where there is one. 1280×720 at 15 frames per second and 1.5 Mbit/s needs about 2 to 3 % CPU on an Intel iMac. Resolution, frame rate and bit rate can be changed under *Camera & Screenshot*; they cost network bandwidth for each client, not on the broker.
- **Security.** The stream is meant for the local network. It uses Digest authentication, so the password does not cross the network in plain text, but the video itself is not encrypted. Enter Home Assistant's address under *Allowed clients* (the settings suggest the broker's address), so that no other device can even try a password. After a wrong password the answer is delayed, and after three wrong tries the connection closes. Do not forward the port to the internet.
- **New password.** *New…* next to the password creates another one. Enter it in Generic Camera afterwards.
- If the chosen camera is not connected, the stream gives no picture instead of using another camera. An iPhone is never used.

## Screenshots

Turn on **Allow screenshots from Home Assistant** under *Camera & Screenshot* in the settings and allow *Screen Recording* when macOS asks. The Mac then gets a *Take screenshot* button, a *Screenshot* image and the sensor *Last screenshot* in Home Assistant.

- **Privacy.** The picture can show messages and open documents. *Allowed apps only* shows the least. Anyone who can write to the command topic on your broker can request it, and anyone who can read the state topics can see it. Use a broker password, and TLS if you do not trust the network.
- **Only on request.** There is one picture per press, at most one every 5 seconds. It is never stored on the Mac or the broker. After a restart of Home Assistant the image is empty until the next screenshot. Home Assistant or your phone may keep a picture you send in a notification.
- **What is in the picture.** Choose the *Capture area* below the switch. It can only be changed on the Mac, not from Home Assistant.

  | Capture area | The picture shows |
  |---|---|
  | *Entire screen* (default) | everything on the main display |
  | *App in front* | only the front window of the active app, on any display. If a dialog is in front, it shows the dialog. This can be any app, also your mail or a password manager |
  | *Allowed apps only* | the windows of the apps you tick under *Screenshot* in [Apps & Shortcuts](settings.md#apps--shortcuts), on the main display. Everything else is black, including the desktop, notifications, menu bar and Dock |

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
