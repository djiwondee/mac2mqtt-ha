import Foundation
import Testing
@testable import Mac2MQTTCore

@Suite struct BackupStatusTests {
    /// Recorded on macOS 15.8.5 during two hourly backups to a network disk.
    private let recorded: [String: String]

    init() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../Fixtures/tmutil-status.json")
        recorded = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: file))
    }

    private func status(_ name: String) throws -> BackupStatus {
        let plist = try #require(recorded[name])
        return try #require(BackupStatus(plist: plist))
    }

    @Test func recordedPhases() throws {
        #expect(try status("Idle") == BackupStatus(running: false, phase: .ready))
        for name in ["MountingDiskImage", "PreparingSourceVolumes"] {
            #expect(try status(name) == BackupStatus(running: true, phase: .preparing), "\(name)")
        }
        #expect(try status("FindingChanges") == BackupStatus(running: true, phase: .preparing, percent: 7))
        for name in ["Finishing", "ThinningPostBackup"] {
            #expect(try status(name) == BackupStatus(running: true, phase: .finishing), "\(name)")
        }
        #expect(try status("Copying") == BackupStatus(running: true, phase: .copying, percent: 61, remainingMinutes: 8))
        // The estimate is missing in the first minutes.
        #expect(try status("Copying-no-estimate") == BackupStatus(running: true, phase: .copying, percent: 12))
    }

    /// Seen by the user: System Settings said 35.8 % while Percent was between 0.28 and 0.29.
    @Test func progressMatchesSystemSettings() {
        func percent(_ done: String, share: String?) -> Int? {
            let bar = share.map { "<key>FractionOfProgressBar</key><real>\($0)</real>" } ?? ""
            return BackupStatus(plist: "<plist version=\"1.0\"><dict><key>Running</key><true/><key>BackupPhase</key><string>Copying</string>\(bar)<key>Progress</key><dict><key>Percent</key><real>\(done)</real></dict></dict></plist>")?.percent
        }
        #expect(percent("0.2867", share: "0.9") == 36)
        #expect(percent("0", share: "0.9") == 10)
        #expect(percent("1", share: "0.9") == 100)
        #expect(percent("0.2867", share: nil) == 29)
        #expect(percent("0.2867", share: "7") == 29)
        #expect(percent("-1", share: "0.9") == nil)
        #expect(percent("1.5", share: "0.9") == nil)
    }

    @Test func unknownThingsDoNotBreakIt() {
        func plist(_ body: String) -> String { "<plist version=\"1.0\"><dict>\(body)</dict></plist>" }
        #expect(BackupStatus(plist: plist("<key>Running</key><true/><key>BackupPhase</key><string>Dreaming</string>")) == .init(running: true, phase: .other))
        #expect(BackupStatus(plist: plist("<key>Running</key><true/><key>BackupPhase</key><string>FindingBackupVol</string>")) == .init(running: true, phase: .preparing))
        #expect(BackupStatus(plist: plist("<key>Running</key><true/>")) == .init(running: true, phase: .other))
        let odd = "<key>Running</key><true/><key>BackupPhase</key><string>Copying</string><key>Progress</key><dict><key>Percent</key><real>-1</real><key>TimeRemaining</key><real>inf</real></dict>"
        #expect(BackupStatus(plist: plist(odd)) == .init(running: true, phase: .copying))
        for text in ["", "Backup session status:\n{\n}", plist("")] { #expect(BackupStatus(plist: text) == nil) }
    }

    @Test func destination() {
        #expect(BackupStatus.hasDestination(plist: "<plist version=\"1.0\"><dict><key>Destinations</key><array><dict/></array></dict></plist>") == true)
        #expect(BackupStatus.hasDestination(plist: "<plist version=\"1.0\"><dict/></plist>") == false)
        #expect(BackupStatus.hasDestination(plist: "tmutil: No destinations configured.") == nil)
    }

    @Test func onlyRunsThatWereSeenCount() {
        let end = Date(timeIntervalSince1970: 1_800_000_000)
        var history = BackupHistory()
        func ended(_ running: Bool, _ seconds: TimeInterval = 0) -> Bool { history.update(running: running, at: end.addingTimeInterval(seconds)) }
        let first = [false, true, true, false].map { ended($0) }
        #expect(first == [false, false, false, true])
        #expect(history.finishedAt == end)
        let idle = ended(false, 60)
        #expect(!idle)
        // Ended while the Mac slept: the time is not known.
        _ = ended(true)
        history.pause()
        let unseen = ended(false, 9000)
        #expect(!unseen)
        #expect(history.finishedAt == end)
    }

    @Test func historySurvivesARestart() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: folder) }
        #expect(BackupHistory.read(fromDirectory: folder) == BackupHistory())
        let history = BackupHistory(finishedAt: Date(timeIntervalSince1970: 1_800_000_000))
        try history.write(toDirectory: folder)
        #expect(BackupHistory.read(fromDirectory: folder) == history)
    }

    @Test func entitiesMatchTheStates() throws {
        for language in Language.allCases {
            var features = Features()
            let device = Discovery.Device(id: "abc", name: "m", model: "Mac14,2", osVersion: "15.8", suggestedArea: nil)
            func components() -> [String: [String: Any]] {
                Discovery(device: device, baseTopic: "b/m", prefix: "homeassistant", version: "1", features: features, language: language).components
            }
            #expect(!components().keys.contains { $0.hasPrefix("backup") })
            features.backup = true
            let all = components()
            let statuses = BackupStatus(running: true, phase: .copying, percent: 5).statuses(finishedAt: nil, language: language)
            #expect(Set(statuses.keys) == Set(BackupStatus.keys))
            for key in BackupStatus.keys { #expect(all[key]?["state_topic"] as? String == "b/m/status/\(key)") }
            let phase = try #require(statuses["backup_phase"])
            #expect((all["backup_phase"]?["options"] as? [String])?.contains(phase) == true)
            #expect(statuses["backup_remaining"] == "None" && statuses["backup_progress"] == "5")
            #expect(all["backup_remaining"]?["enabled_by_default"] as? Bool == false)
            #expect(all["backup_finished_at"]?["name"] as? String == (language == .german ? "Letzter Backup-Lauf beendet" : "Last backup run ended"))
        }
    }

    @Test func offByDefaultAndOnlyWithABackupDisk() {
        var config = AppConfig(computerName: "m", mqtt: .init(host: "h", port: 1883, username: nil, password: nil, useTLS: false, keepAliveSeconds: 30), topics: .init(base: "b"))
        func features(_ disk: Bool) -> Features { Features(config: config, hasBattery: false, hasBrightness: false, hasBackupDisk: disk, screenSavers: []) }
        #expect(!features(true).backup)
        config.timeMachine = .init(enabled: true)
        #expect(features(true).backup && !features(false).backup)
    }
}
