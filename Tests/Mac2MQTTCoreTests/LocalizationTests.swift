import Foundation
import Testing

/// Wo Menschen den Namen lesen, steht der ausgeschriebene Name, nicht der Dateiname „Mac2MQTT-HA“.
@Suite struct LocalizationTests {
    private func strings(_ language: String) throws -> [String: String] {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "../../Localization/\(language).lproj/Localizable.strings").standardized
        let data = try Data(contentsOf: file)
        return try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String])
    }

    @Test func updateMessagesUseTheReadableName() throws {
        let german = try strings("de")
        for key in ["Mac2MQTT for Home Assistant %@ is up to date.",
                    "Mac2MQTT for Home Assistant %@ is available",
                    "Mac2MQTT for Home Assistant %@ is available. Click to see what is new."] {
            let value = try #require(german[key], "missing German text for \(key)")
            #expect(value.hasPrefix("Mac2MQTT für Home Assistant %@"))
        }
    }

    @Test func noGermanTextUsesTheShortName() throws {
        for (key, value) in try strings("de") {
            #expect(!key.contains("Mac2MQTT-HA") && !value.contains("Mac2MQTT-HA"), "\(key)")
        }
    }
}
