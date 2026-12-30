import Testing
@testable import Mac2MQTTCore

@Suite struct ReleaseNotesTests {
    @Test func keepsInlineMarkdownAndDropsTheFixedFooter() {
        let notes = """
        ## 2.1b
        **New**
        - **Lock screen.** Locks the Mac, see [README](https://example.com).
        - Values like `ac_power`
          are gone.

        Read this.

        **Download** (macOS 14 or later)
        - Apple silicon: `Mac2MQTT-HA-ARM.zip`
        """
        #expect(ReleaseNotes.blocks(notes) == [
            .heading("2.1b"), .heading("New"),
            .bullet("**Lock screen.** Locks the Mac, see [README](https://example.com)."),
            .bullet("Values like `ac_power` are gone."),
            .paragraph("Read this."),
        ])
    }
}

@Suite struct ConfigSummaryTests {
    @Test func listsTheSettingsButNotThePassword() {
        let config = AppConfig(computerName: "Studio", mqtt: .init(host: "broker", port: 1883, username: "mac", password: "geheim",
                                                                  useTLS: false, keepAliveSeconds: 60),
                               topics: .init(base: "mac2mqtt"), homeAssistant: .init(language: "de"), apps: ["Music"])
        let line = config.logSummary(hasPassword: true)
        #expect(line == "Settings: broker broker:1883, TLS off, user mac, password set, topics mac2mqtt/Studio, discovery on (homeassistant), language de, area none, camera off, stream off, screenshot off, network wake off, brightness off, lock on, media on, time machine off, macOS updates off, apps Music, monitored apps none, shortcuts none")
        #expect(!line.contains("geheim"))
    }
}
