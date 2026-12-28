import Foundation

/// Updates that macOS offers, as listed by `softwareupdate --list`.
public struct SoftwareUpdateList: Equatable, Sendable {
    public struct Item: Equatable, Sendable {
        public let title: String
        public let version: String

        public init(title: String, version: String) {
            self.title = title
            self.version = version
        }

        /// "macOS Sequoia 15.8.6" already has its version in the title, "Safari" does not.
        var name: String { title.contains(version) ? title : "\(title) \(version)" }
    }

    public var items: [Item]

    public init(items: [Item]) { self.items = items }

    /// nil if the output is not understood. An empty list always means that macOS said there is nothing:
    /// a changed format must never look like an up-to-date Mac.
    ///
    /// - Parameter errors: `softwareupdate` writes "No new software available." there.
    public init?(status: Int32, output: String, errors: String) {
        guard status == 0 else { return nil }
        let lines = output.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        let labels = lines.indices.filter { lines[$0].hasPrefix("* Label:") }
        guard !labels.isEmpty else {
            guard (output + errors).contains("No new software available"), !output.contains("found the following") else { return nil }
            items = []
            return
        }
        items = []
        for index in labels {
            guard lines.indices.contains(index + 1), let item = Self.item(lines[index + 1]) else { return nil }
            items.append(item)
        }
    }

    /// "Title: Safari, Version: 26.1, Size: 187651KiB, Recommended: YES, "
    private static func item(_ line: String) -> Item? {
        guard line.hasPrefix("Title: "), let version = line.range(of: ", Version: ") else { return nil }
        let title = line[..<version.lowerBound].dropFirst("Title: ".count).trimmingCharacters(in: .whitespaces)
        let number = line[version.upperBound...].prefix { $0 != "," }.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty, !number.isEmpty else { return nil }
        return Item(title: title, version: number)
    }

    /// The newest macOS within the installed major version, or the installed one. A new major version is
    /// an upgrade that people decide on themselves; it only counts among the pending updates.
    public func latestVersion(installed: String) -> String {
        guard let current = AppVersion(installed) else { return installed }
        return items.filter { $0.title.hasPrefix("macOS ") }
            .compactMap { item in AppVersion(item.version).map { (item.version, $0) } }
            .filter { $0.1.numbers.first == current.numbers.first && $0.1 > current }
            .max { $0.1 < $1.1 }?.0 ?? installed
    }

    /// State of Home Assistant's update entity.
    public func updatePayload(installed: String) -> String {
        Self.json(["installed_version": installed, "latest_version": latestVersion(installed: installed),
                   "title": "macOS", "in_progress": false])
    }

    /// Number and names of all updates; without a list, the number is unknown.
    public static func pendingPayload(_ list: SoftwareUpdateList?) -> String {
        json(["count": list.map { $0.items.count as Any } ?? NSNull(), "updates": list?.items.map(\.name) ?? []])
    }

    private static func json(_ object: [String: Any]) -> String {
        let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
        return data.map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }

    public static let keys = ["macos_update", "pending_updates", "check_updates"]
}

/// When the service asks macOS for updates. Uses the time of day, so that the time asleep counts too.
public struct UpdateCheckSchedule: Equatable, Sendable {
    public static let interval: TimeInterval = 12 * 3600
    /// After an answer that was not understood or did not come.
    public static let retryInterval: TimeInterval = 3600
    /// Between two searches that somebody asked for.
    public static let searchInterval: TimeInterval = 60

    private var next: Date?
    private var lastStart: Date?
    private var lastSearch: Date?
    public private(set) var isRunning = false

    public init() {}

    /// - Returns: whether the check may start; it counts as running from then on.
    public mutating func startIfDue(at now: Date) -> Bool {
        // A clock that was set back must not stop the checks.
        if let next, let lastStart, now < next, now >= lastStart { return false }
        guard !isRunning else { return false }
        isRunning = true
        lastStart = now
        return true
    }

    /// A search that somebody asked for. At most one at a time and one per minute.
    public mutating func startSearch(at now: Date) -> Bool {
        if let lastSearch, (0..<Self.searchInterval).contains(now.timeIntervalSince(lastSearch)) { return false }
        guard !isRunning else { return false }
        isRunning = true
        lastStart = now
        lastSearch = now
        return true
    }

    public mutating func finish(understood: Bool, at now: Date) {
        isRunning = false
        next = now.addingTimeInterval(understood ? Self.interval : Self.retryInterval)
    }
}
