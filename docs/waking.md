# Waking the Mac from sleep

[← Back to the README](../README.md)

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

## A wake button on the Mac's device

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

## Limits

- Whether a MacBook can be woken on battery is decided by *Wake for network access* in *System Settings → Battery → Options*: *Only on Power Adapter*, *Always* or *Never*. Mac2MQTT-HA adds no limit of its own. With *Always*, a MacBook with Apple silicon also woke on battery in tests, but less reliably than on the power adapter.
- After a long sleep a Mac can go into standby and drop the network completely. Then nothing wakes it over the network. When that happens depends on the model.
- The private Wi-Fi address macOS uses per network is no problem. The service reports the address the Mac actually uses in that network.
- *Power Nap* does not help: during its wake-ups macOS runs only its own services.
