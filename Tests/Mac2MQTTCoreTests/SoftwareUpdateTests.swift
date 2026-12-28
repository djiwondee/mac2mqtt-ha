import Foundation
import Testing
@testable import Mac2MQTTCore

/// The format follows the text inside `softwareupdate` of macOS 15.8.5; no update was on offer to record one.
private let several = """
Software Update Tool

Finding available software
Software Update found the following new or updated software:
* Label: Safari26.4SequoiaAuto-26.4
\tTitle: Safari, Version: 26.4, Size: 187651KiB, Recommended: YES, \u{20}
* Label: macOS Sequoia 15.8.6-24H410
\tTitle: macOS Sequoia 15.8.6, Version: 15.8.6, Size: 3012345KiB, Recommended: YES, Action: restart, \u{20}
* Label: macOS Golden Gate 27.4-26E100
\tTitle: macOS Golden Gate 27.4, Version: 27.4, Size: 7012345KiB, Recommended: YES, Action: restart, \u{20}
"""

@Suite struct SoftwareUpdateTests {
    private func list(_ output: String, errors: String = "", status: Int32 = 0) -> SoftwareUpdateList? {
        SoftwareUpdateList(status: status, output: output, errors: errors)
    }

    private func object(_ json: String) throws -> NSDictionary {
        try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? NSDictionary)
    }

    @Test func nothingNew() throws {
        // Recorded: the answer is on the error output.
        let none = try #require(list("Software Update Tool\n\n", errors: "No new software available.\n"))
        #expect(none.items.isEmpty)
        #expect(try object(none.updatePayload(installed: "15.8.5")) == ["installed_version": "15.8.5", "latest_version": "15.8.5", "title": "macOS", "in_progress": false])
        #expect(try object(SoftwareUpdateList.pendingPayload(none)) == ["count": 0, "updates": [String]()])
    }

    @Test func aNewMajorVersionOnlyCounts() throws {
        let updates = try #require(list(several))
        #expect(updates.latestVersion(installed: "15.8.5") == "15.8.6")
        #expect(updates.latestVersion(installed: "15.8.6") == "15.8.6")
        #expect(updates.latestVersion(installed: "27.3.1") == "27.4")
        #expect(updates.latestVersion(installed: "14.7") == "14.7")
        #expect(try object(SoftwareUpdateList.pendingPayload(updates))
                == ["count": 3, "updates": ["Safari 26.4", "macOS Sequoia 15.8.6", "macOS Golden Gate 27.4"]])
    }

    @Test func aStrangeAnswerIsNeverUpToDate() {
        #expect(list("") == nil)
        #expect(list("Software Update Tool\n") == nil)
        #expect(list("Can’t connect to the Apple Software Update server", status: 1) == nil)
        #expect(list("", errors: "No new software available.", status: 1) == nil)
        #expect(list("Software Update found the following new or updated software:\n- New format 1.0") == nil)
        #expect(list("* Label: A-1\n\tName: A, Number: 1") == nil)
        #expect(list("* Label: A-1") == nil)
        #expect(list(several + "\n* Label: B-1\n\tTitle: B, Version: , Size: 1KiB") == nil)
        #expect(SoftwareUpdateList.pendingPayload(nil) == #"{"count":null,"updates":[]}"#)
    }

    @Test func schedule() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var schedule = UpdateCheckSchedule()
        func due(_ seconds: TimeInterval) -> Bool { schedule.startIfDue(at: start + seconds) }
        func search(_ seconds: TimeInterval) -> Bool { schedule.startSearch(at: start + seconds) }
        let first = due(0), whileRunning = [due(1), search(2)]
        #expect(first && whileRunning == [false, false])
        schedule.finish(understood: true, at: start + 3)
        let early = due(3600), searches = [search(3700)]
        #expect(!early && searches == [true])
        schedule.finish(understood: true, at: start + 3705)
        let again = [search(3730), search(3761)]
        #expect(again == [false, true])
        schedule.finish(understood: false, at: start + 3765)
        let retry = [due(3800), due(3765 + 3600)]
        #expect(retry == [false, true])
        schedule.finish(understood: true, at: start + 8000)
        let later = [due(8000 + 12 * 3600 - 1), due(8000 + 12 * 3600)]
        #expect(later == [false, true])
        schedule.finish(understood: true, at: start + 60000)
        let clockSetBack = due(-5000)
        #expect(clockSetBack)
    }

    @Test func commandsNeedTheSwitch() throws {
        var features = Features()
        for (name, payload) in [("macos_update", "install"), ("check_updates", "check")] {
            #expect(throws: Command.Rejected.self) { try Command.parse(name: name, payload: payload, features: features) }
        }
        features.softwareUpdates = true
        #expect(try Command.parse(name: "macos_update", payload: "install", features: features) == .openSoftwareUpdate)
        #expect(try Command.parse(name: "check_updates", payload: "check", features: features) == .checkUpdates)
        for (name, payload) in [("macos_update", "15.8.6"), ("macos_update", ""), ("check_updates", "install")] {
            #expect(throws: Command.Rejected.self) { try Command.parse(name: name, payload: payload, features: features) }
        }
    }

    @Test func entities() throws {
        var features = Features()
        features.softwareUpdates = true
        let all = Discovery(device: .init(id: "abc", name: "m", model: "Mac14,2", osVersion: "15.8", suggestedArea: nil),
                            baseTopic: "b/m", prefix: "homeassistant", version: "1", features: features, language: .german).components
        let update = try #require(all["macos_update"])
        #expect(update["platform"] as? String == "update" && update["payload_install"] as? String == "install")
        #expect(update["command_topic"] as? String == "b/m/command/macos_update")
        #expect(update["entity_category"] as? String == "diagnostic" && all["check_updates"]?["entity_category"] as? String == "diagnostic")
        // Home Assistant refuses both kinds of availability together.
        #expect(update["availability_topic"] == nil && update["availability_mode"] as? String == "all")
        #expect((update["availability"] as? [[String: String]])?.map { $0["topic"] } == ["b/m/status/alive", "b/m/status/updates_known"])
        #expect(all["pending_updates"]?["name"] as? String == "Ausstehende Updates")
        #expect(all["check_updates"]?["payload_press"] as? String == "check")
    }

    @Test func simulationOnlyInBetas() {
        var config = AppConfig(computerName: "m", mqtt: .init(host: "h", port: 1883, username: nil, password: nil, useTLS: false, keepAliveSeconds: 30),
                               topics: .init(base: "b"), softwareUpdates: .init(enabled: true, simulate: "15.9"))
        #expect(config.simulatedUpdate(appVersion: "v2.6.0-beta.1") == "15.9")
        #expect(config.simulatedUpdate(appVersion: "v2.6.0") == nil)
        config.softwareUpdates?.simulate = "soon"
        #expect(config.simulatedUpdate(appVersion: "v2.6.0-beta.1") == nil)
        config.softwareUpdates = .init(simulate: "15.9")
        #expect(config.simulatedUpdate(appVersion: "v2.6.0-beta.1") == nil && !config.softwareUpdatesEnabled)
    }
}
