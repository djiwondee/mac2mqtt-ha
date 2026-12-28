import Foundation

/// What `tmutil status -X` says about Time Machine. The command is not documented by Apple, so
/// everything unknown is accepted and shown as "other" or as unknown.
public struct BackupStatus: Equatable, Sendable {
    public enum Phase: String, CaseIterable, Sendable {
        case ready, preparing, copying, finishing, other
    }

    public var running: Bool
    public var phase: Phase
    /// Of the whole backup, as System Settings shows it. Only while looking for changes and copying.
    /// It does not reach 100: macOS goes on to finishing before that.
    public var percent: Int?
    /// macOS's own estimate, only while copying, and often far off.
    public var remainingMinutes: Int?

    public init(running: Bool, phase: Phase, percent: Int? = nil, remainingMinutes: Int? = nil) {
        self.running = running
        self.phase = phase
        self.percent = percent
        self.remainingMinutes = remainingMinutes
    }

    /// nil if this is not the property list that `tmutil status -X` writes.
    public init?(plist: String) {
        guard let root = Self.dictionary(plist), let running = root["Running"] as? Bool else { return nil }
        self.init(running: running, phase: running ? Self.phase(root["BackupPhase"] as? String) : .ready)
        // Each phase fills its share of the progress bar: looking for changes 0.1, then copying 0.9.
        let share = (root["FractionOfProgressBar"] as? Double).flatMap { $0 > 0 && $0 <= 1 ? $0 : nil }
        if root["BackupPhase"] as? String == "FindingChanges", let share, let done = root["FractionDone"] as? Double {
            percent = Self.percent(share * done)
        }
        guard phase == .copying, let progress = root["Progress"] as? [String: Any] else { return }
        if let done = progress["Percent"] as? Double {
            percent = Self.percent(done < 0 ? done : 1 - (share ?? 1) * (1 - done))
        }
        // More than a month is no estimate, and Int() must not get infinity.
        if let seconds = progress["TimeRemaining"] as? Double, (0...2_678_400).contains(seconds) {
            remainingMinutes = Int((seconds / 60).rounded(.up))
        }
    }

    /// nil for macOS's -1, which stands for unknown.
    private static func percent(_ fraction: Double) -> Int? {
        (0...1).contains(fraction) ? Int((fraction * 100).rounded()) : nil
    }

    private static func phase(_ name: String?) -> Phase {
        switch name {
        // Seen on macOS 15.8.5, except Starting, MountingBackupVol and ThinningPreBackup.
        case "Starting", "FindingBackupVol", "MountingDiskImage", "MountingBackupVol", "PreparingSourceVolumes", "FindingChanges", "ThinningPreBackup": .preparing
        case "Copying": .copying
        case "Finishing", "ThinningPostBackup": .finishing
        default: .other
        }
    }

    /// Whether `tmutil destinationinfo -X` names a backup disk; nil if the answer is not understood.
    public static func hasDestination(plist: String) -> Bool? {
        guard let root = dictionary(plist) else { return nil }
        return !((root["Destinations"] as? [Any]) ?? []).isEmpty
    }

    private static func dictionary(_ plist: String) -> [String: Any]? {
        (try? PropertyListSerialization.propertyList(from: Data(plist.utf8), format: nil)) as? [String: Any]
    }
}

/// Remembers when a backup run ended, also across restarts of the service. Only runs the service has
/// seen itself count, and only their end: `tmutil status` does not say whether a run was successful.
public struct BackupHistory: Codable, Equatable, Sendable {
    public private(set) var finishedAt: Date?
    private var wasRunning = false

    private enum CodingKeys: String, CodingKey { case finishedAt }

    public init(finishedAt: Date? = nil) { self.finishedAt = finishedAt }

    /// - Returns: whether a run has just ended.
    public mutating func update(running: Bool, at date: Date) -> Bool {
        defer { wasRunning = running }
        guard wasRunning, !running else { return false }
        finishedAt = date
        return true
    }

    /// While the Mac sleeps or the service is not running, a run can end unseen; its time is not known then.
    public mutating func pause() { wasRunning = false }

    public static let fileName = "backup.json"

    public func write(toDirectory directory: String) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(self).write(to: URL(fileURLWithPath: "\(directory)/\(Self.fileName)"), options: .atomic)
    }

    /// Empty if the file is missing or cannot be read.
    public static func read(fromDirectory directory: String) -> BackupHistory {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: "\(directory)/\(fileName)")) else { return .init() }
        return (try? decoder.decode(Self.self, from: data)) ?? .init()
    }
}

extension BackupStatus {
    /// Topics below "status/". "None" is Home Assistant's word for unknown.
    public func statuses(finishedAt: Date?, language: Language) -> [String: String] {
        ["backup_running": String(running),
         "backup_phase": language.name(of: phase),
         "backup_progress": percent.map(String.init) ?? "None",
         "backup_remaining": remainingMinutes.map(String.init) ?? "None",
         "backup_finished_at": finishedAt?.ISO8601Format() ?? "None"]
    }

    public static let keys = ["backup_running", "backup_phase", "backup_progress", "backup_remaining", "backup_finished_at"]
}

extension Language {
    public func name(of phase: BackupStatus.Phase) -> String {
        switch phase {
        case .ready: self == .german ? "Bereit" : "Ready"
        case .preparing: self == .german ? "Vorbereitung" : "Preparing"
        case .copying: self == .german ? "Kopieren" : "Copying"
        case .finishing: self == .german ? "Abschluss" : "Finishing"
        case .other: self == .german ? "Andere" : "Other"
        }
    }
}
