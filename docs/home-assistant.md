# Ideas and examples for Home Assistant

[← Back to the README](../README.md)

## Ideas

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

## Notifications and speech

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

## Shortcuts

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

[Sending a text to a shortcut](features.md#sending-a-text-to-a-shortcut) shows how to build a shortcut for the second one. Act when a shortcut has failed:

```yaml
triggers:
  - trigger: state
    entity_id: sensor.my_macbook_last_shortcut
    to: "Failed"
```

With German entity names the state is `Fehlgeschlagen`.

## Backups

Keep the Mac awake for its backup: this condition in the automation that sends it to sleep only lets it through while no backup is running.

```yaml
conditions:
  - condition: state
    entity_id: binary_sensor.my_macbook_backup_running
    state: "off"
```

## Dashboard with Mushroom cards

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

More examples: [camera snapshot](camera-and-screenshots.md#camera-snapshots), [screenshot sent to a phone](camera-and-screenshots.md#screenshots), [waking the Mac](waking.md#waking-the-mac-from-sleep), [opening an app on a locked Mac](features.md#opening-an-app-on-a-locked-mac).
