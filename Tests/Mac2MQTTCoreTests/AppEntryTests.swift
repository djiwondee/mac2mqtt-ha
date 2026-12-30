import Testing
@testable import Mac2MQTTCore

private let ids = ["Safari": "com.apple.Safari", "/Applications/Mail.app": "com.apple.mail", "com.apple.Notes": "com.apple.Notes"]
private let names = ["com.apple.Safari": "Safari", "com.apple.mail": "Mail", "com.apple.Notes": "Notes", "com.example.tool": "Tool"]

private func merge(_ apps: [String], _ monitored: [String]) -> [AppEntry] {
    AppEntry.merge(apps: apps, monitored: monitored, bundleID: { ids[$0] }, name: { names[$0] })
}

@Suite struct AppEntryTests {
    @Test func listsAreMergedOverTheBundleID() {
        let entries = merge(["Safari", "/Applications/Mail.app"], ["com.apple.notes", "com.apple.MAIL", "com.apple.Notes"])
        #expect(entries.map(\.start) == [true, true, false])
        #expect(entries.map(\.monitor) == [false, true, true])
        #expect(entries.map(\.name) == ["Safari", "/Applications/Mail.app", "com.apple.notes"])
    }

    @Test(arguments: [
        (["Safari", "/Applications/Mail.app", "com.apple.Notes"], ["com.apple.mail"]),
        (["Gone App", "draw.io"], ["com.example.gone"]),   // nothing found on this Mac
        ([], ["com.apple.Safari", "com.apple.mail"]), ([], [])
    ])
    func openingAndSavingChangesNothing(apps: [String], monitored: [String]) {
        #expect(merge(apps, monitored).startable == apps)
        #expect(merge(apps, monitored).monitored == monitored)
    }

    /// An app in an unusual folder is found by its bundle ID, but not by the name in `apps`.
    @Test func anUnresolvedNameIsRecognised() {
        let entries = merge(["tool"], ["com.example.tool"])
        #expect(entries == [AppEntry(name: "tool", bundleID: "com.example.tool", start: true, monitor: true)])
    }

    @Test func twoEntriesForOneAppStayAndAreMonitoredOnce() {
        let entries = merge(["Safari", "com.apple.Notes", "Safari"], ["com.apple.Safari"])
        #expect(entries.count == 3)
        #expect(entries.monitored == ["com.apple.Safari"])
    }

    @Test func withoutTicksAnAppIsNotSaved() {
        var entries = merge(["Safari", "Gone App"], [])
        entries[0].start = false
        #expect(entries.startable == ["Gone App"] && entries.monitored.isEmpty)
    }

    @Test func sameAppNeedsTheSameBundleIDOrName() {
        let safari = AppEntry(name: "Safari", bundleID: "com.apple.Safari", start: true, monitor: false)
        #expect(safari.isSameApp(as: .init(name: "Other", bundleID: "com.apple.safari", start: false, monitor: true)))
        #expect(!safari.isSameApp(as: .init(name: "Safari", bundleID: "com.example.safari", start: true, monitor: false)))
        #expect(safari.isSameApp(as: .init(name: "safari", bundleID: nil, start: true, monitor: false)))
    }
}

@Suite struct AppEntryScreenshotTests {
    @Test func ticksStayIndependent() {
        let rows = AppEntry.merge(apps: ["Mail"], monitored: ["com.b"], screenshot: ["com.apple.mail", "COM.B", "com.c"],
                                  bundleID: { $0 == "Mail" ? "com.apple.mail" : nil }, name: { _ in nil })
        #expect(rows == [AppEntry(name: "Mail", bundleID: "com.apple.mail", start: true, monitor: false, screenshot: true),
                         AppEntry(name: "com.b", bundleID: "COM.B", start: false, monitor: true, screenshot: true),
                         AppEntry(name: "com.c", bundleID: "com.c", start: false, monitor: false, screenshot: true)])
        #expect(rows.startable == ["Mail"] && rows.monitored == ["COM.B"] && rows.pictured == ["com.apple.mail", "COM.B", "com.c"])
        #expect(!AppEntry(name: "x", bundleID: nil, start: false, monitor: false).isSaved)
    }
}
