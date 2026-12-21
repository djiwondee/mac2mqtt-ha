import Testing
@testable import Mac2MQTTCore

@Suite struct ReleaseNotesTests {
    @Test func dropsMarkdownAndTheFixedFooter() {
        let notes = """
        **New**
        - **Lock screen.** Locks the Mac, see [README](https://example.com).
        - Values like `ac_power` are gone.

        **Download** (macOS 14 or later)
        - Apple silicon: `Mac2MQTT-HA-ARM.zip`
        """
        #expect(ReleaseNotes.summary(notes) == "New\n• Lock screen. Locks the Mac, see README.\n• Values like ac_power are gone.")
    }

    @Test func cutsAtALineWhenTooLong() {
        let notes = (1...50).map { "- Item \($0) with some text" }.joined(separator: "\n")
        let summary = ReleaseNotes.summary(notes, limit: 100)
        #expect(summary.count <= 102)
        #expect(summary.hasSuffix("\n…"))
        #expect(summary.hasPrefix("• Item 1 with some text"))
    }
}

@Suite struct ConfigSummaryTests {
    @Test func listsTheSettingsButNotThePassword() {
        let config = AppConfig(computerName: "Studio", mqtt: .init(host: "broker", port: 1883, username: "mac", password: "geheim",
                                                                  useTLS: false, keepAliveSeconds: 60),
                               topics: .init(base: "mac2mqtt"), homeAssistant: .init(language: "de"), apps: ["Music"])
        let line = config.logSummary(hasPassword: true)
        #expect(line == "Settings: broker broker:1883, TLS off, user mac, password set, topics mac2mqtt/Studio, discovery on (homeassistant), language de, area none, camera off, stream off, network wake off, apps Music")
        #expect(!line.contains("geheim"))
    }
}
