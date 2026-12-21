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
