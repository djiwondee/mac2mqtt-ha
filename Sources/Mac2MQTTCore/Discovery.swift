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
    public let features: Features
    public let language: Language
    /// Variable entities announced before. Those that are gone now are removed from Home Assistant.
    public var announcedBefore = VariableEntities()

    public init(device: Device, baseTopic: String, prefix: String, version: String, features: Features, language: Language) {
        self.device = device
        self.baseTopic = baseTopic
        self.prefix = prefix
        self.version = version
        self.features = features
        self.language = language
    }

    /// Home Assistant erlaubt in der Kennung nur [a-zA-Z0-9_-].
    public var objectID: String {
        "mac2mqtt_" + String(device.id.map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") ? $0 : "_" })
    }

    public var topic: String { "\(prefix)/device/\(objectID)/config" }

    /// Entities this Mac does not have right now, or no longer with this platform, with their platform.
    public var absentComponents: [String: String] {
        let components = components
        return optionalPlatforms.merging(announcedBefore.platforms) { fixed, _ in fixed }
            .filter { components[$0.key]?["platform"] as? String != $0.value }
    }

    /// Entities whose keys come from a list in the settings, with their platform.
    public var variableComponents: [String: String] {
        Dictionary(features.monitoredApps.map { ($0.key, "binary_sensor") } + features.shortcuts.map { ($0.key, $0.platform) },
                   uniquingKeysWith: { first, _ in first })
    }

    private var optionalPlatforms: [String: String] {
        ["battery": "sensor", "plugged_in": "binary_sensor", "charging": "binary_sensor",
         "app": "select", "screensaver": "select", "snapshot": "image", "take_snapshot": "button",
         Screenshot.imageKey: "image", Screenshot.buttonKey: "button", Screenshot.lastResultKey: "sensor",
         "camera_stream": "switch", "camera_stream_clients": "sensor", "camera_stream_url": "sensor",
         "wake_port": "sensor", "brightness": "number", "lock_screen": "button",
         "media_playing": "binary_sensor", "media_title": "sensor", "media_artist": "sensor", "media_app": "sensor",
         "media_playback": "switch", "play_pause": "button",
         "macos_update": "update", "pending_updates": "sensor", "check_updates": "button",
         "backup_running": "binary_sensor", "backup_phase": "sensor", "backup_progress": "sensor",
         "backup_remaining": "sensor", "backup_finished_at": "sensor",
         AppMonitorState.activeAppKey: "sensor", Shortcut.lastRunKey: "sensor",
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
        let apps = features.apps, screenSavers = features.screenSavers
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
        if features.media {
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
        if features.networkWake {
            add("wake_port", "sensor", "Wake port", icon: "mdi:power-sleep", [
                "state_topic": status("wake_port"), "entity_category": "diagnostic"
            ])
        }
        if features.battery {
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
        if features.brightness {
            add("brightness", "number", "Display brightness", icon: "mdi:brightness-6", [
                "state_topic": status("brightness"), "command_topic": command("brightness"),
                "min": 0, "max": 100, "step": 1, "mode": "slider", "unit_of_measurement": "%"
            ])
        }
        toggle("display_power", "Display power", icon: "mdi:monitor", state: "display", command: "display", on: "wake", off: "sleep")

        button("sleep", "Sleep", icon: "mdi:power-sleep", command: "sleep", press: "sleep")
        if features.lock { button("lock_screen", "Lock screen", icon: "mdi:lock", command: "lock", press: "lock") }
        button("display_sleep", "Display sleep", icon: "mdi:monitor-off", command: "display", press: "sleep")
        button("display_wake", "Display wake", icon: "mdi:monitor-shimmer", command: "display", press: "wake")
        button("start_screensaver", "Start screensaver", icon: "mdi:monitor-star", command: "screensaver", press: "start")
        button("shutdown", "Shutdown", icon: "mdi:power", command: "shutdown", press: "shutdown")

        if !apps.isEmpty {
            add("app", "select", "App", icon: "mdi:apps", [
                "state_topic": status("app"), "command_topic": command("app"), "options": apps
            ])
        }
        if !features.monitoredApps.isEmpty {
            var names: [String] = []
            for name in features.monitoredApps.map(\.name) + [language.otherApp] where !names.contains(name) { names.append(name) }
            // With the options, Home Assistant offers the names when somebody builds an automation.
            add(AppMonitorState.activeAppKey, "sensor", "Active app", icon: "mdi:application-outline", [
                "state_topic": status(AppMonitorState.activeAppKey), "device_class": "enum", "options": names
            ])
            for app in features.monitoredApps { binarySensor(app.key, app.name, ["device_class": "running"]) }
        }
        if !features.shortcuts.isEmpty {
            for shortcut in features.shortcuts {
                let press = shortcut.takesText ? [:] : ["payload_press": "run"]
                add(shortcut.key, shortcut.platform, shortcut.title, icon: "mdi:layers-triple",
                    press.merging(["command_topic": command(shortcut.commandName)]) { own, _ in own })
            }
            add(Shortcut.lastRunKey, "sensor", "Last shortcut", icon: "mdi:layers-triple-outline", [
                "state_topic": status(Shortcut.lastRunKey), "value_template": "{{ value_json.state }}",
                "device_class": "enum", "options": ShortcutStatus.State.allCases.map(language.name(of:)),
                "json_attributes_topic": status(Shortcut.lastRunKey),
                "json_attributes_template": "{{ {'shortcut': value_json.shortcut, 'started_at': value_json.started_at, 'duration': value_json.duration} | to_json }}"
            ])
        }
        if !screenSavers.isEmpty {
            add("screensaver", "select", "Screensaver", icon: "mdi:monitor-star", [
                "state_topic": status("screensaver"), "command_topic": command("screensaver"), "options": screenSavers
            ])
        }

        if features.softwareUpdates {
            // Home Assistant lists an update under Settings only if it has an install button.
            add("macos_update", "update", "macOS update", [
                "state_topic": status("macos_update"), "command_topic": command("macos_update"), "payload_install": "install",
                // Without a category Home Assistant puts it under Controls; updates never go under Sensors.
                "entity_category": "diagnostic"
            ])
            // Once Home Assistant knows a version it cannot forget it, so "unknown" has to be "unavailable".
            for key in ["availability_topic", "payload_available", "payload_not_available"] { result["macos_update"]?[key] = nil }
            result["macos_update"]?["availability"] = ["alive", "updates_known"].map {
                ["topic": status($0), "payload_available": "true", "payload_not_available": "false"]
            }
            result["macos_update"]?["availability_mode"] = "all"
            add("pending_updates", "sensor", "Pending updates", icon: "mdi:package-down", [
                "state_topic": status("pending_updates"), "value_template": "{{ value_json.count }}",
                "json_attributes_topic": status("pending_updates"),
                "json_attributes_template": "{{ {'updates': value_json.updates} | to_json }}"
            ])
            button("check_updates", "Check for updates", icon: "mdi:update", command: "check_updates", press: "check")
            result["check_updates"]?["entity_category"] = "diagnostic"   // beside the update
        }
        if features.backup {
            binarySensor("backup_running", "Backup running", ["device_class": "running"])
            add("backup_phase", "sensor", "Backup phase", icon: "mdi:backup-restore", [
                "state_topic": status("backup_phase"), "device_class": "enum",
                "options": BackupStatus.Phase.allCases.map(language.name(of:))
            ])
            add("backup_progress", "sensor", "Backup progress", icon: "mdi:progress-upload", [
                "state_topic": status("backup_progress"), "unit_of_measurement": "%"
            ])
            // Hidden until somebody turns it on in Home Assistant, because macOS's estimate is often far off.
            add("backup_remaining", "sensor", "Backup time remaining", [
                "state_topic": status("backup_remaining"), "device_class": "duration", "unit_of_measurement": "min",
                "enabled_by_default": false
            ])
            add("backup_finished_at", "sensor", "Last backup run ended", [
                "state_topic": status("backup_finished_at"), "device_class": "timestamp"
            ])
        }

        if features.snapshots {
            add("snapshot", "image", "Camera snapshot", icon: "mdi:camera", [
                "image_topic": status("snapshot"), "content_type": "image/jpeg"
            ])
            button("take_snapshot", "Take snapshot", icon: "mdi:camera-iris", command: "snapshot", press: "snapshot")
        }
        if features.screenshot {
            add(Screenshot.imageKey, "image", "Screenshot", icon: "mdi:monitor-screenshot", [
                "image_topic": status("screenshot"), "content_type": "image/jpeg"
            ])
            button(Screenshot.buttonKey, "Take screenshot", icon: "mdi:monitor-screenshot", command: "screenshot", press: "screenshot")
            add(Screenshot.lastResultKey, "sensor", "Last screenshot", icon: "mdi:monitor-eye", [
                "state_topic": status(Screenshot.lastResultKey), "device_class": "enum",
                "options": Screenshot.Result.allCases.map(language.name(of:))
            ])
        }
        if features.cameraStream {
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
