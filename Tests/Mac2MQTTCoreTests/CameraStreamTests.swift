import Foundation
import Testing
import Yams
@testable import Mac2MQTTCore

/// Settings, command and discovery entities of the camera stream.
@Suite struct CameraStreamTests {
    private let host = "imac.local"

    @Test func defaultsWithoutSettings() {
        let settings = StreamSettings(nil, defaultHost: host)
        #expect(settings.url == "rtsp://imac.local:8554/camera")
        #expect(settings.resolution == .init(width: 1280, height: 720))
        #expect(settings.fps == 15)
        #expect(settings.bitrateKbps == 1500)
        #expect(settings.allowedClients.isEmpty)
        #expect(settings.username == "mac2mqtt")
        #expect(settings.problems.isEmpty)
    }

    @Test func ownSettingsAreUsed() {
        let settings = StreamSettings(.init(host: "192.168.1.20", port: 9554, path: "office", resolution: "1920X1080", fps: 30,
                                            bitrateKbps: 4000, allowedClients: ["192.168.1.5", " ::ffff:192.168.1.6 ", ""],
                                            username: "ha"), defaultHost: host)
        #expect(settings.url == "rtsp://192.168.1.20:9554/office")
        #expect(settings.resolution.text == "1920x1080")
        #expect(settings.fps == 30 && settings.bitrateKbps == 4000)
        #expect(settings.allowedClients == ["192.168.1.5", "192.168.1.6"])
        #expect(settings.username == "ha")
        #expect(settings.problems.isEmpty)
    }

    @Test func ipv6HostIsBracketedInTheURL() {
        #expect(StreamSettings(.init(host: "fd00::5"), defaultHost: host).url == "rtsp://[fd00::5]:8554/camera")
    }

    @Test func invalidValuesFallBackToDefaultsAndAreReported() {
        let settings = StreamSettings(.init(host: "bad host/x", port: 554, path: "../etc", resolution: "4k", fps: 60,
                                            bitrateKbps: 100_000, username: "a:b"), defaultHost: host)
        #expect(settings.url == "rtsp://imac.local:8554/camera")
        #expect(settings.resolution.text == "1280x720")
        #expect(settings.fps == 15 && settings.bitrateKbps == 1500 && settings.username == "mac2mqtt")
        #expect(settings.problems.count == 7)
    }

    @Test func clientListWithOnlyInvalidEntriesLetsNobodyIn() {
        let settings = StreamSettings(.init(allowedClients: ["homeassistant"]), defaultHost: host)
        #expect(!settings.allows(client: "192.168.1.5"))
        #expect(settings.problems.count == 1)
    }

    @Test func allowedClientsAreCheckedBeforeLogin() {
        let open = StreamSettings(.init(allowedClients: []), defaultHost: host)
        #expect(open.allows(client: "10.0.0.9"))

        let limited = StreamSettings(.init(allowedClients: ["192.168.1.5", "fe80::1"]), defaultHost: host)
        #expect(limited.allows(client: "192.168.1.5"))
        #expect(limited.allows(client: "::ffff:192.168.1.5"))
        #expect(limited.allows(client: "fe80::1%en0"))
        #expect(!limited.allows(client: "192.168.1.50"))
        #expect(!limited.allows(client: "not an address"))
    }

    @Test func configReadsAndWritesTheStream() throws {
        let yaml = """
            computerName: m
            mqtt: {host: h, port: 1883, useTLS: false, keepAliveSeconds: 30}
            topics: {base: mac2mqtt}
            camera:
              snapshots: false
              device: "0x1420000005ac8600"
              stream: {enabled: true, port: 8600, allowedClients: ["192.168.1.5"]}
            """
        let config = try YAMLDecoder().decode(AppConfig.self, from: yaml)
        #expect(config.streamEnabled)
        #expect(config.camera?.device == "0x1420000005ac8600")
        #expect(config.camera?.stream?.port == 8600)
        let again = try YAMLDecoder().decode(AppConfig.self, from: try YAMLEncoder().encode(config))
        #expect(again == config)
        #expect(config.logSummary(hasPassword: false).contains("stream allowed"))

        let without = try YAMLDecoder().decode(AppConfig.self, from: "computerName: m\nmqtt: {host: h, port: 1883, useTLS: false, keepAliveSeconds: 30}\ntopics: {base: mac2mqtt}")
        #expect(!without.streamEnabled)
    }

    @Test func commandNeedsThePermissionOnTheMac() throws {
        func parse(_ payload: String, allowed: Bool) throws -> Command {
            var features = Features()
            features.cameraStream = allowed
            return try Command.parse(name: "camera_stream", payload: payload, features: features)
        }
        #expect(try parse("on", allowed: true) == .cameraStream(true))
        #expect(try parse(" off\n", allowed: true) == .cameraStream(false))
        for payload in ["true", "ON", "", "on;rm -rf /"] {
            #expect(throws: Command.Rejected.self) { try parse(payload, allowed: true) }
        }
        #expect(throws: Command.Rejected.self) { try parse("on", allowed: false) }
        #expect(Command.cameraStream(true).logText == "camera_stream on")
    }

    private func discovery(stream: Bool, language: Language = .english) -> Discovery {
        var features = Features()
        features.cameraStream = stream
        return Discovery(device: .init(id: "abc", name: "m", model: "Mac14,2", osVersion: "15.8", suggestedArea: nil),
                         baseTopic: "mac2mqtt/m", prefix: "homeassistant", version: "2.1b", features: features, language: language)
    }

    private func components(_ discovery: Discovery, removingAbsent: Bool = false) throws -> [String: [String: Any]] {
        let root = try JSONSerialization.jsonObject(with: Data(try discovery.payload(removingAbsent: removingAbsent).utf8)) as? [String: Any]
        return try #require(root?["components"] as? [String: [String: Any]])
    }

    @Test func streamEntitiesOnlyWhenAllowed() throws {
        let all = try components(discovery(stream: true))
        let toggle = try #require(all["camera_stream"])
        #expect(toggle["platform"] as? String == "switch")
        #expect(toggle["command_topic"] as? String == "mac2mqtt/m/command/camera_stream")
        #expect(toggle["state_topic"] as? String == "mac2mqtt/m/status/camera_stream")
        #expect(toggle["payload_on"] as? String == "on" && toggle["payload_off"] as? String == "off")
        #expect(toggle["state_on"] as? String == "true" && toggle["state_off"] as? String == "false")
        #expect(all["camera_stream_clients"]?["state_topic"] as? String == "mac2mqtt/m/status/camera_stream_clients")
        #expect(all["camera_stream_url"]?["entity_category"] as? String == "diagnostic")

        let off = try components(discovery(stream: false))
        #expect(off["camera_stream"] == nil && off["camera_stream_clients"] == nil && off["camera_stream_url"] == nil)
        let removing = try components(discovery(stream: false), removingAbsent: true)
        #expect(removing["camera_stream"] as? [String: String] == ["platform": "switch"])
        #expect(removing["camera_stream_url"] as? [String: String] == ["platform": "sensor"])
    }

    @Test func streamEntitiesHaveGermanNames() throws {
        let all = try components(discovery(stream: true, language: .german))
        #expect(all["camera_stream"]?["name"] as? String == "Kamerastream")
        #expect(all["camera_stream_url"]?["name"] as? String == "Kamerastream-URL")
    }
}
