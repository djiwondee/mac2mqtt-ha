import Foundation
import Testing
@testable import Mac2MQTTCore

@Suite struct AppLaunchRequestTests {
    private let calendar = URL(fileURLWithPath: "/System/Applications/Calendar.app")

    @Test(arguments: [("Safari", AppLaunchRequest.name("Safari")), ("Visual Studio Code", .name("Visual Studio Code")),
                      ("com.apple.mail", .bundleID("com.apple.mail")), ("/Applications/A.app", .path("/Applications/A.app"))])
    func entryIsRecognised(entry: String, expected: AppLaunchRequest) {
        #expect(AppLaunchRequest(entry: entry) == expected)
    }

    @Test(arguments: ["calendar", "Kalender", "com.apple.ical", "/System/Applications/Calendar.app"])
    func findsTheRunningApp(entry: String) {
        #expect(AppLaunchRequest(entry: entry).matches(bundleID: "com.apple.iCal", name: "Kalender", url: calendar))
    }

    @Test(arguments: ["Mail", "com.apple.mail", "/Applications/Calendar.app"])
    func otherAppsDoNotMatch(entry: String) {
        #expect(!AppLaunchRequest(entry: entry).matches(bundleID: "com.apple.iCal", name: "Kalender", url: calendar))
    }

    @Test func nameWithADotIsFound() {
        let app = URL(fileURLWithPath: "/Applications/draw.io.app")
        #expect(AppLaunchRequest(entry: "draw.io").matches(bundleID: "com.jgraph.drawio.desktop", name: "draw.io", url: app))
    }

    /// `open` would run it in Terminal.
    @Test func aBareProgramIsNeverMatched() {
        let tool = URL(fileURLWithPath: "/tmp/Safari")
        for entry in ["Safari", "/tmp/Safari"] { #expect(!AppLaunchRequest(entry: entry).matches(bundleID: nil, name: "Safari", url: tool)) }
        #expect(!AppLaunchRequest(entry: "Safari").matches(bundleID: nil, name: "Safari", url: nil))
    }
}
