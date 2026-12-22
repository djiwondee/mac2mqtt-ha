import Foundation

/// Baut die Discovery-Nachricht für Home Assistant: eine retained Nachricht pro Mac, die alle
/// Entitäten enthält (https://www.home-assistant.io/integrations/mqtt/, „Device discovery“).
public struct Discovery {
    public struct Device {
        public let id: String
        public let name: String
        public let model: String
        public let osVersion: String
        public let suggestedArea: String?
        /// MAC-Adresse fürs Aufwecken. Home Assistant führt das Gerät damit mit anderen Einträgen
        /// zusammen, die dieselbe Adresse kennen, etwa vom Router.
        public let mac: String?

        public init(id: String, name: String, model: String, osVersion: String, suggestedArea: String?, mac: String? = nil) {
            self.id = id
            self.name = name
            self.model = model
            self.osVersion = osVersion
            self.suggestedArea = suggestedArea
            self.mac = mac
        }
    }

    public let device: Device
    public let baseTopic: String
    public let prefix: String
    public let version: String
    public let hasBattery: Bool
    /// Whether there is a built-in display whose brightness can be set.
    public let hasBrightness: Bool
    /// Whether locking the screen and media are turned on in the settings.
    public let hasLock: Bool
    public let hasMedia: Bool
    public let apps: [String]
    public let screenSavers: [String]
    public let hasCamera: Bool
    /// Whether the camera stream is allowed in the settings; adds its switch and sensors.
    public let hasCameraStream: Bool
    /// Whether waking over the network is on; adds the "Wake port" sensor.
    public let hasNetworkWake: Bool
    public let language: Language

    public init(device: Device, baseTopic: String, prefix: String, version: String,
                hasBattery: Bool, apps: [String], screenSavers: [String], hasCamera: Bool, hasCameraStream: Bool = false,
                hasNetworkWake: Bool = false, hasBrightness: Bool = false, hasLock: Bool = true, hasMedia: Bool = true, language: Language) {
        self.device = device
        self.baseTopic = baseTopic
        self.prefix = prefix
        self.version = version
        self.hasBattery = hasBattery
        self.hasBrightness = hasBrightness
        self.hasLock = hasLock
        self.hasMedia = hasMedia
        self.apps = apps
        self.screenSavers = screenSavers
        self.hasCamera = hasCamera
        self.hasCameraStream = hasCameraStream
        self.hasNetworkWake = hasNetworkWake
        self.language = language
    }

    /// Home Assistant erlaubt in der Kennung nur [a-zA-Z0-9_-].
    public var objectID: String {
        "mac2mqtt_" + String(device.id.map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") ? $0 : "_" })
    }

    public var topic: String { "\(prefix)/device/\(objectID)/config" }

    /// Entitäten, die es auf diesem Mac gerade nicht gibt, mit ihrem Typ.
    public var absentComponents: [String: String] {
        optionalPlatforms.filter { components[$0.key] == nil }
    }

    private var optionalPlatforms: [String: String] {
        ["battery": "sensor", "plugged_in": "binary_sensor", "charging": "binary_sensor",
         "app": "select", "screensaver": "select", "snapshot": "image", "take_snapshot": "button",
         "camera_stream": "switch", "camera_stream_clients": "sensor", "camera_stream_url": "sensor",
         "wake_port": "sensor", "brightness": "number", "lock_screen": "button",
         "media_playing": "binary_sensor", "media_title": "sensor", "media_artist": "sensor", "media_app": "sensor",
         "media_playback": "switch", "play_pause": "button",
         // bis 1.0b: Rohwerte wie „ac_power“, die Home Assistant nicht übersetzen kann
         "power_source": "sensor"]
    }

    /// - Parameter removingAbsent: Nennt fehlende Entitäten nur mit ihrem Typ. Home Assistant löscht
    ///   sie dann, falls es sie von früher kennt. Danach muss die Nachricht ohne sie folgen.
    public func payload(removingAbsent: Bool = false) throws -> String {
        var all: [String: [String: Any]] = components
        if removingAbsent {
            for (key, platform) in absentComponents { all[key] = ["platform": platform] }
        }
        var deviceInfo: [String: Any] = [
            "identifiers": [objectID],
            "name": device.name,
            "manufacturer": "Apple",
            "model": device.model,
            "sw_version": "macOS \(device.osVersion)"
        ]
        if let area = device.suggestedArea, !area.isEmpty { deviceInfo["suggested_area"] = area }
        if let mac = device.mac { deviceInfo["connections"] = [["mac", mac]] }

        let root: [String: Any] = [
            "device": deviceInfo,
            "origin": ["name": "mac2mqtt", "sw_version": version],
            "components": all
        ]
        let data = try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys, .withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }

    var components: [String: [String: Any]] {
        var result: [String: [String: Any]] = [:]

        func add(_ key: String, _ platform: String, _ name: String, icon: String? = nil, _ options: [String: Any]) {
            var entity = options
            entity["platform"] = platform
            entity["unique_id"] = "\(objectID)_\(key)"
            entity["name"] = language == .german ? Language.germanNames[key] ?? name : name
            if let icon { entity["icon"] = icon }
            // „Alive“ ist selbst das Verfügbarkeits-Topic und soll „aus“ statt „nicht verfügbar“ zeigen.
            // Die Adressen braucht man gerade dann, wenn der Mac schläft.
            if !Self.alwaysAvailable.contains(key) {
                entity["availability_topic"] = status("alive")
                entity["payload_available"] = "true"
                entity["payload_not_available"] = "false"
            }
            result[key] = entity
        }

        func binarySensor(_ key: String, _ name: String, icon: String? = nil, _ extra: [String: Any] = [:]) {
            add(key, "binary_sensor", name, icon: icon, extra.merging([
                "state_topic": status(key), "payload_on": "true", "payload_off": "false"
            ]) { own, _ in own })
        }

        func button(_ key: String, _ name: String, icon: String, command name2: String, press: String) {
            add(key, "button", name, icon: icon, ["command_topic": command(name2), "payload_press": press])
        }

        func toggle(_ key: String, _ name: String, icon: String, state: String, command name2: String, on: String, off: String) {
            add(key, "switch", name, icon: icon, [
                "state_topic": status(state), "state_on": "true", "state_off": "false",
                "command_topic": command(name2), "payload_on": on, "payload_off": off
            ])
        }

        binarySensor("alive", "Alive", ["device_class": "connectivity", "entity_category": "diagnostic"])
        binarySensor("display", "Display", icon: "mdi:monitor")
        binarySensor("locked", "Locked", icon: "mdi:lock")   // device_class lock bedeutet bei „an“ das Gegenteil
        add("display_changed_at", "sensor", "Display changed at", [
            "state_topic": status("display_changed_at"), "device_class": "timestamp", "entity_category": "diagnostic"
        ])
        if hasMedia {
            binarySensor("media_playing", "Media playing", icon: "mdi:play-circle")
            for (key, name, icon) in [("title", "Media title", "mdi:music-note"), ("artist", "Media artist", "mdi:account-music"),
                                      ("app", "Media app", "mdi:application-outline")] {
                add("media_\(key)", "sensor", name, icon: icon, [
                    "state_topic": status("media"), "value_template": "{{ value_json.\(key) }}"
                ])
            }
            toggle("media_playback", "Media playback", icon: "mdi:play-pause", state: "media_playing",
                   command: "media_playback", on: "play", off: "pause")
            button("play_pause", "Play pause", icon: "mdi:play-pause", command: "media_playback", press: "toggle")
        }
        add("mac_address", "sensor", "MAC address", icon: "mdi:ethernet", [
            "state_topic": status("mac_address"), "entity_category": "diagnostic"
        ])
        add("ip_address", "sensor", "IP address", icon: "mdi:ip-network", [
            "state_topic": status("ip_address"), "entity_category": "diagnostic"
        ])
        if hasNetworkWake {
            add("wake_port", "sensor", "Wake port", icon: "mdi:power-sleep", [
                "state_topic": status("wake_port"), "entity_category": "diagnostic"
            ])
        }
        if hasBattery {
            add("battery", "sensor", "Battery", [
                "state_topic": status("battery"), "device_class": "battery", "state_class": "measurement",
                "unit_of_measurement": "%", "entity_category": "diagnostic"
            ])
            // Mit Geräteklasse übersetzt Home Assistant den Zustand selbst („Eingesteckt“, „Lädt“).
            binarySensor("plugged_in", "Power adapter", ["device_class": "plug", "entity_category": "diagnostic"])
            binarySensor("charging", "Charging", ["device_class": "battery_charging", "entity_category": "diagnostic"])
        }

        add("volume", "number", "Volume", icon: "mdi:volume-high", [
            "state_topic": status("volume"), "command_topic": command("volume"),
            "min": 0, "max": 100, "step": 1, "mode": "slider", "unit_of_measurement": "%"
        ])
        toggle("mute", "Mute", icon: "mdi:volume-off", state: "mute", command: "mute", on: "true", off: "false")
        if hasBrightness {
            add("brightness", "number", "Display brightness", icon: "mdi:brightness-6", [
                "state_topic": status("brightness"), "command_topic": command("brightness"),
                "min": 0, "max": 100, "step": 1, "mode": "slider", "unit_of_measurement": "%"
            ])
        }
        toggle("display_power", "Display power", icon: "mdi:monitor", state: "display", command: "display", on: "wake", off: "sleep")

        button("sleep", "Sleep", icon: "mdi:power-sleep", command: "sleep", press: "sleep")
        if hasLock { button("lock_screen", "Lock screen", icon: "mdi:lock", command: "lock", press: "lock") }
        button("display_sleep", "Display sleep", icon: "mdi:monitor-off", command: "display", press: "sleep")
        button("display_wake", "Display wake", icon: "mdi:monitor-shimmer", command: "display", press: "wake")
        button("start_screensaver", "Start screensaver", icon: "mdi:monitor-star", command: "screensaver", press: "start")
        button("shutdown", "Shutdown", icon: "mdi:power", command: "shutdown", press: "shutdown")

        if !apps.isEmpty {
            add("app", "select", "App", icon: "mdi:apps", [
                "state_topic": status("app"), "command_topic": command("app"), "options": apps
            ])
        }
        if !screenSavers.isEmpty {
            add("screensaver", "select", "Screensaver", icon: "mdi:monitor-star", [
                "state_topic": status("screensaver"), "command_topic": command("screensaver"), "options": screenSavers
            ])
        }

        if hasCamera {
            add("snapshot", "image", "Camera snapshot", icon: "mdi:camera", [
                "image_topic": status("snapshot"), "content_type": "image/jpeg"
            ])
            button("take_snapshot", "Take snapshot", icon: "mdi:camera-iris", command: "snapshot", press: "snapshot")
        }
        if hasCameraStream {
            toggle("camera_stream", "Camera stream", icon: "mdi:cctv", state: "camera_stream", command: "camera_stream", on: "on", off: "off")
            add("camera_stream_clients", "sensor", "Camera stream clients", icon: "mdi:eye", [
                "state_topic": status("camera_stream_clients"), "state_class": "measurement"
            ])
            add("camera_stream_url", "sensor", "Camera stream URL", icon: "mdi:link-variant", [
                "state_topic": status("camera_stream_url"), "entity_category": "diagnostic"
            ])
        }

        // Eingabefelder für die Oberfläche; „notify“ hat dort keine, taugt aber für Automationen und lange Texte.
        func textField(_ key: String, _ name: String, icon: String, _ extra: [String: Any] = [:]) {
            add("\(key)_text", "text", name, icon: icon, extra.merging([
                "command_topic": command(key), "state_topic": status(key),
                "value_template": "{{ value_json.text }}", "max": 255
            ]) { own, _ in own })
        }
        // Home Assistant setzt den Namen des Zuhauses als Titel ein; der Dienst selbst kennt ihn nicht.
        let homeAsTitle = ["command_template":
            "{{ {'default_title': state_attr('zone.home', 'friendly_name'), 'message': value} | to_json }}"]
        textField("notification", "Notification text", icon: "mdi:message-text", homeAsTitle)
        textField("say", "Say text", icon: "mdi:account-voice")

        add("notification", "notify", "Notification", icon: "mdi:message-text",
            homeAsTitle.merging(["command_topic": command("notification")]) { own, _ in own })
        add("say", "notify", "Say", icon: "mdi:account-voice", ["command_topic": command("say")])
        return result
    }

    /// Zustand der Eingabefelder: „…“, solange der Befehl läuft, danach leer. So lässt sich derselbe
    /// Text noch einmal senden, und er selbst landet nicht im Verlauf von Home Assistant.
    public static func textFieldState(busy: Bool) -> String {
        busy ? #"{"text":"…"}"# : #"{"text":""}"#   // eine leere Nachricht würde das retained Topic löschen
    }

    /// Eine Entität, wie Home Assistant sie anlegt, für die Übersicht in den Einstellungen.
    public struct Entity: Equatable, Sendable {
        public let key: String
        /// Typ in Home Assistant, etwa „sensor“ oder „button“.
        public let platform: String
        /// Name in der gewählten Sprache.
        public let name: String
    }

    public var entities: [Entity] {
        components.map { Entity(key: $0.key, platform: $0.value["platform"] as? String ?? "", name: $0.value["name"] as? String ?? $0.key) }
            .sorted { $0.key < $1.key }
    }

    static let alwaysAvailable: Set<String> = ["alive", "mac_address", "ip_address", "wake_port"]

    private func status(_ name: String) -> String { "\(baseTopic)/status/\(name)" }
    private func command(_ name: String) -> String { "\(baseTopic)/command/\(name)" }
}
