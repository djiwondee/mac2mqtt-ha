import Foundation
import Testing
@testable import Mac2MQTTCore

private func makeDiscovery(hasBattery: Bool = true, apps: [String] = ["Safari"], screenSavers: [String] = ["Fliqlo"], hasCamera: Bool = true,
                           hasCameraStream: Bool = true, hasNetworkWake: Bool = true, hasBrightness: Bool = true, hasLock: Bool = true, hasMedia: Bool = true, id: String = "abc123", area: String? = "Büro", mac: String? = nil, language: Language = .english) -> Discovery {
    var features = Features()
    features.battery = hasBattery
    features.apps = apps
    features.screenSavers = screenSavers
    features.snapshots = hasCamera
    features.cameraStream = hasCameraStream
    features.networkWake = hasNetworkWake
    features.brightness = hasBrightness
    features.lock = hasLock
    features.media = hasMedia
    return Discovery(device: .init(id: id, name: "my-macbook", model: "Mac14,2", osVersion: "15.8", suggestedArea: area, mac: mac),
                     baseTopic: "mac2mqtt/my-macbook", prefix: "homeassistant", version: "1.0", features: features, language: language)
}

private func decode(_ payload: String) throws -> [String: Any] {
    try #require(try JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any])
}

private func components(_ payload: String) throws -> [String: [String: Any]] {
    try #require(try decode(payload)["components"] as? [String: [String: Any]])
}

@Suite struct DiscoveryTests {
    @Test func topicFollowsDeviceDiscoveryFormat() {
        #expect(makeDiscovery().topic == "homeassistant/device/mac2mqtt_abc123/config")
        #expect(makeDiscovery(id: "a/b+ü").objectID == "mac2mqtt_a_b__")
    }

    @Test func rootContainsDeviceAndOrigin() throws {
        let root = try decode(makeDiscovery().payload())
        let device = try #require(root["device"] as? [String: Any])
        #expect(device["identifiers"] as? [String] == ["mac2mqtt_abc123"])
        #expect(device["name"] as? String == "my-macbook")
        #expect(device["manufacturer"] as? String == "Apple")
        #expect(device["model"] as? String == "Mac14,2")
        #expect(device["sw_version"] as? String == "macOS 15.8")
        #expect(device["suggested_area"] as? String == "Büro")
        #expect((root["origin"] as? [String: Any])?["name"] as? String == "mac2mqtt")
    }

    @Test func macAddressLinksTheDevice() throws {
        let withMAC = makeDiscovery(mac: "38:f9:d3:09:ad:3e")
        let device = try #require(try decode(withMAC.payload())["device"] as? [String: Any])
        #expect(device["connections"] as? [[String]] == [["mac", "38:f9:d3:09:ad:3e"]])
        #expect((try decode(makeDiscovery().payload())["device"] as? [String: Any])?["connections"] == nil)
    }

    @Test func areaIsOmittedWhenNotSet() throws {
        for area in [nil, ""] {
            let device = try decode(makeDiscovery(area: area).payload())["device"] as? [String: Any]
            #expect(device?["suggested_area"] == nil)
        }
    }

    @Test func everyComponentHasPlatformAndUniqueID() throws {
        let all = try components(makeDiscovery().payload())
        #expect(all.count == 37)
        #expect(all.values.allSatisfy { $0["platform"] is String && $0["name"] is String })
        #expect(Set(all.values.compactMap { $0["unique_id"] as? String }).count == all.count)
    }

    @Test func availabilityUsesAliveExceptForAliveItself() throws {
        for (key, entity) in try components(makeDiscovery().payload()) {
            let topic = entity["availability_topic"] as? String
            #expect(topic == (Discovery.alwaysAvailable.contains(key) ? nil : "mac2mqtt/my-macbook/status/alive"), "\(key)")
        }
    }

    @Test func missingHardwareAndEmptyListsAreLeftOut() throws {
        let discovery = makeDiscovery(hasBattery: false, apps: [], screenSavers: [], hasCamera: false, hasCameraStream: false)
        let all = try components(discovery.payload())
        for key in ["battery", "plugged_in", "charging", "power_source", "app", "screensaver", "snapshot", "take_snapshot"] { #expect(all[key] == nil) }

        let removing = try components(discovery.payload(removingAbsent: true))
        #expect(removing["battery"] as? [String: String] == ["platform": "sensor"])
        #expect(removing["charging"] as? [String: String] == ["platform": "binary_sensor"])
        #expect(removing["app"] as? [String: String] == ["platform": "select"])
        #expect(removing["snapshot"] as? [String: String] == ["platform": "image"])
        #expect(removing["take_snapshot"] as? [String: String] == ["platform": "button"])
    }

    /// Home Assistant übersetzt nur Zustände mit Geräteklasse, nicht die Rohwerte eines Sensors.
    @Test func powerStateUsesTranslatedDeviceClasses() throws {
        let all = try components(makeDiscovery().payload())
        #expect(all["plugged_in"]?["device_class"] as? String == "plug")
        #expect(all["charging"]?["device_class"] as? String == "battery_charging")
        #expect(all["power_source"] == nil)
        #expect(try components(makeDiscovery().payload(removingAbsent: true))["power_source"] as? [String: String] == ["platform": "sensor"])
    }

    @Test func snapshotIsAnImageWithAButton() throws {
        let all = try components(makeDiscovery().payload())
        let image = try #require(all["snapshot"]), button = try #require(all["take_snapshot"])
        #expect(image["platform"] as? String == "image")
        #expect(image["image_topic"] as? String == "mac2mqtt/my-macbook/status/snapshot")
        #expect(image["content_type"] as? String == "image/jpeg")
        #expect(image["image_encoding"] == nil)   // das Bild kommt binär, nicht als Base64
        #expect(button["platform"] as? String == "button")
        #expect(button["command_topic"] as? String == "mac2mqtt/my-macbook/command/snapshot")
    }

    @Test func namesFollowTheLanguage() throws {
        let english = try components(makeDiscovery().payload()), german = try components(makeDiscovery(language: .german).payload())
        #expect(Set(german.keys).union([AppMonitorState.activeAppKey, Shortcut.lastRunKey] + Screenshot.keys + BackupStatus.keys + SoftwareUpdateList.keys) == Set(Language.germanNames.keys))   // these have tests of their own
        #expect(english["volume"]?["name"] as? String == "Volume")
        #expect(german["volume"]?["name"] as? String == "Lautstärke")
        #expect(Set(german.values.compactMap { $0["name"] as? String }).count == german.count)
        for (key, entity) in german { #expect(entity["unique_id"] as? String == english[key]?["unique_id"] as? String) }
    }

    @Test func statesAreTranslated() {
        func differ(_ name: (Language) -> String) -> Bool { name(.english) != name(.german) && !name(.english).isEmpty && !name(.german).isEmpty }
        for state in ShortcutStatus.State.allCases { #expect(differ { $0.name(of: state) }, "\(state)") }
        for phase in BackupStatus.Phase.allCases { #expect(differ { $0.name(of: phase) }, "\(phase)") }
        for result in Screenshot.Result.allCases { #expect(differ { $0.name(of: result) }, "\(result)") }
        #expect(differ { $0.otherApp })
        #expect(differ { $0.updateNotification.message })
    }

    @Test func mediaInfoIsCompleteAndShortEnough() throws {
        let info = try decode(MediaInfo(title: "  Lied \"1\"\n", artist: "", app: "Musik").payload)
        #expect(info["title"] as? String == "Lied \"1\"")
        #expect(info["artist"] is NSNull)
        #expect(info["app"] as? String == "Musik")
        #expect(MediaInfo(title: String(repeating: "👩‍👩‍👧", count: 200)).title?.unicodeScalars.count == 255)
    }

    @Test func languageFallsBackToEnglish() {
        #expect(Language.preferred(from: ["de-DE", "en-US"]) == .german)
        #expect(Language.preferred(from: ["fr-FR", "de-DE"]) == .english)
        #expect(Language.preferred(from: []) == .english)
        #expect(Language(identifier: "DE") == .german)
        #expect(Language(identifier: "den") == nil)
    }

    @Test func textFieldsMatchTheirState() throws {
        let all = try components(makeDiscovery().payload())
        for name in ["say", "notification"] {
            let field = try #require(all["\(name)_text"])
            #expect(field["state_topic"] as? String == "mac2mqtt/my-macbook/status/\(name)")
            #expect(field["command_topic"] as? String == "mac2mqtt/my-macbook/command/\(name)")
            #expect(field["value_template"] as? String == "{{ value_json.text }}")
        }
        for key in ["notification", "notification_text"] {
            #expect((all[key]?["command_template"] as? String)?.contains("zone.home") == true)
        }
        #expect(try decode(Discovery.textFieldState(busy: false))["text"] as? String == "")
        #expect(try decode(Discovery.textFieldState(busy: true))["text"] as? String == "…")
    }

    /// Was Home Assistant laut Discovery sendet, muss die Befehlsprüfung auch annehmen.
    @Test func advertisedCommandsAreAccepted() throws {
        let prefix = "mac2mqtt/my-macbook/command/"
        for (key, entity) in try components(makeDiscovery().payload()) {
            guard let topic = entity["command_topic"] as? String else { continue }
            #expect(topic.hasPrefix(prefix))
            var payloads = ["payload_press", "payload_on", "payload_off"].compactMap { entity[$0] as? String }
            payloads += entity["options"] as? [String] ?? []
            if entity["platform"] as? String == "number" { payloads = ["0", "100"] }
            if ["notify", "text"].contains(entity["platform"] as? String) { payloads = ["Hallo"] }
            #expect(!payloads.isEmpty)
            for payload in payloads {
                #expect(throws: Never.self, "\(key) \(payload)") {
                    try Command.parse(name: String(topic.dropFirst(prefix.count)), payload: payload, features: makeDiscovery().features)
                }
            }
        }
    }

    @Test func brightnessNeedsABuiltInDisplay() throws {
        let entity = try #require(try components(makeDiscovery().payload())["brightness"])
        #expect(entity["platform"] as? String == "number")
        #expect(entity["state_topic"] as? String == "mac2mqtt/my-macbook/status/brightness")
        #expect(entity["command_topic"] as? String == "mac2mqtt/my-macbook/command/brightness")
        let without = makeDiscovery(hasBrightness: false)
        #expect(try components(without.payload())["brightness"] == nil)
        #expect(without.absentComponents["brightness"] == "number")
    }

    @Test func turnedOffFeaturesAreRemoved() throws {
        let discovery = makeDiscovery(hasLock: false, hasMedia: false)
        let all = try components(discovery.payload()), before = try components(makeDiscovery().payload())
        let removing = try components(discovery.payload(removingAbsent: true))
        let gone = ["lock_screen", "media_playing", "media_title", "media_artist", "media_app", "media_playback", "play_pause"]
        #expect(Set(before.keys).subtracting(all.keys) == Set(gone))
        for key in gone { #expect(removing[key] as? [String: String] == ["platform": before[key]?["platform"] as? String ?? ""], "\(key)") }
        #expect(all["locked"] != nil)
    }

    @Test func wakePortIsAvailableWhileTheMacSleeps() throws {
        let entity = try #require(try components(makeDiscovery().payload())["wake_port"])
        #expect(entity["state_topic"] as? String == "mac2mqtt/my-macbook/status/wake_port")
        #expect(entity["availability_topic"] == nil)
        #expect(try components(makeDiscovery(language: .german).payload())["wake_port"]?["name"] as? String == "Weck-Port")
        let without = makeDiscovery(hasNetworkWake: false)
        #expect(try components(without.payload())["wake_port"] == nil)
        #expect(without.absentComponents["wake_port"] == "sensor")
    }

    /// The messages v2.4.0 sent, recorded before `Features` was introduced: nothing may change for existing entities.
    @Test func existingEntitiesAreUnchanged() throws {
        let mac = "38:f9:d3:00:00:01"
        #expect(try makeDiscovery(mac: mac).payload() == fixture("discovery-2.4-full-en"))
        #expect(try makeDiscovery(mac: mac, language: .german).payload() == fixture("discovery-2.4-full-de"))
        let least = makeDiscovery(hasBattery: false, apps: [], screenSavers: [], hasCamera: false, hasCameraStream: false, hasNetworkWake: false,
                                  hasBrightness: false, hasLock: false, hasMedia: false, mac: mac)
        // Removals of entities that came later are fine, the ones from v2.4.0 have to be there.
        let removing = try components(least.payload(removingAbsent: true)), before = try components(fixture("discovery-2.4-removing"))
        for (key, entity) in before { #expect(removing[key] as NSDictionary? == entity as NSDictionary, "\(key)") }
    }

    private func fixture(_ name: String) throws -> String {
        try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "../Fixtures/\(name).json").standardized, encoding: .utf8)
    }

    @Test func variableEntitiesAreRemovedWhenTheyAreGone() throws {
        var discovery = makeDiscovery()
        #expect(discovery.absentComponents["gone"] == nil)
        discovery.announcedBefore = .init(platforms: ["gone": "binary_sensor", "volume": "number", "mute": "button"])
        // "mute" was a button before: it is removed first and then announced as what it is now.
        let absent = discovery.absentComponents.filter { !(BackupStatus.keys + SoftwareUpdateList.keys).contains($0.key) }
        #expect(absent == ["gone": "binary_sensor", "mute": "button", "power_source": "sensor", "active_app": "sensor", "last_shortcut": "sensor", "screenshot": "image", "take_screenshot": "button", "last_screenshot": "sensor"])
        #expect(try components(discovery.payload(removingAbsent: true))["gone"] as? [String: String] == ["platform": "binary_sensor"])
        #expect(try components(discovery.payload())["gone"] == nil)
        #expect(try components(discovery.payload())["mute"]?["platform"] as? String == "switch")
    }

    @Test func variableEntitiesSurviveTheFile() throws {
        let directory = NSTemporaryDirectory() + UUID().uuidString
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: directory) }
        var entities = VariableEntities.read(fromDirectory: directory)
        #expect(entities.platforms.isEmpty)
        let isNew = entities.remember(["a": "button", "b": "binary_sensor"])
        #expect(isNew)
        let isNewAgain = entities.remember(["a": "button"])   // "b" is gone, but still known
        #expect(!isNewAgain)
        try entities.write(toDirectory: directory)
        #expect(VariableEntities.read(fromDirectory: directory).platforms == ["a": "button", "b": "binary_sensor"])
        try Data("broken".utf8).write(to: URL(fileURLWithPath: "\(directory)/\(VariableEntities.fileName)"))
        #expect(VariableEntities.read(fromDirectory: directory).platforms.isEmpty)
    }
}
