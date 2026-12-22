import Foundation
import Testing
import Yams
@testable import Mac2MQTTCore

private let minimal = """
computerName: my-macbook
mqtt: {host: 127.0.0.1, port: 1883, useTLS: false, keepAliveSeconds: 30}
topics: {base: mac2mqtt}
intervals: {volumeSeconds: 2, batterySeconds: 60}

"""

@Suite struct ConfigTests {
    @Test func olderConfigsStillLoad() throws {
        let config = try YAMLDecoder().decode(AppConfig.self, from: minimal)
        #expect(config.discoveryEnabled)
        #expect(config.discoveryPrefix == "homeassistant")
        #expect(config.allowedApps.isEmpty)
        #expect(!config.snapshotsEnabled)
        #expect(!config.brightnessEnabled)
        #expect(config.lockEnabled && config.mediaEnabled)   // an update must not take them away
        #expect(config.baseTopic == "mac2mqtt/my-macbook")
    }

    @Test func savingKeepsHomeAssistantAndApps() throws {
        let yaml = minimal + "homeAssistant: {discovery: false, suggestedArea: Büro}\napps: [Safari]\ncamera: {snapshots: true}\ndisplay: {brightness: true}\nlock: {enabled: false}\nmedia: {enabled: false}\n"
        let config = try YAMLDecoder().decode(AppConfig.self, from: yaml)
        let again = try YAMLDecoder().decode(AppConfig.self, from: try YAMLEncoder().encode(config))
        #expect(again == config)
        #expect(again.homeAssistant?.suggestedArea == "Büro")
        #expect(!again.discoveryEnabled)
        #expect(again.snapshotsEnabled)
        #expect(again.brightnessEnabled)
        #expect(!again.lockEnabled && !again.mediaEnabled)
    }

    @Test func appListIsCleanedUp() throws {
        var config = try YAMLDecoder().decode(AppConfig.self, from: minimal)
        config.apps = [" Safari ", "", "safari", "Mail"]
        #expect(config.allowedApps == ["Safari", "Mail"])
    }

    @Test func statusAndAppLocationSurviveTheFile() throws {
        let directory = NSTemporaryDirectory() + UUID().uuidString
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: directory) }
        #expect(ConnectionStatus.read(fromDirectory: directory) == nil)
        let status = ConnectionStatus(state: .rejected, broker: "broker.local")
        try status.write(toDirectory: directory)
        #expect(ConnectionStatus.read(fromDirectory: directory) == status)
        #expect(AppLocation.read(fromDirectory: directory) == nil)
        try AppLocation.write("/Applications/Mac2MQTT.app", toDirectory: directory)
        #expect(AppLocation.read(fromDirectory: directory) == "/Applications/Mac2MQTT.app")
    }
}
