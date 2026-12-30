import Foundation

/// A row under Apps & Shortcuts in the settings. `apps`, `appMonitor` and `screenshot.apps` in mac2mqtt.yaml
/// stay separate lists; the settings show them as one.
public struct AppEntry: Equatable, Sendable {
    /// What `apps` holds: name, bundle ID or path. For an app that is only monitored, its name.
    public var name: String
    /// nil if the app was not found on this Mac. It can then only be started, but stays on the list.
    public var bundleID: String?
    public var start: Bool
    public var monitor: Bool
    /// Whether its windows may be in a screenshot of the allowed apps.
    public var screenshot: Bool

    public init(name: String, bundleID: String?, start: Bool, monitor: Bool, screenshot: Bool = false) {
        self.name = name
        self.bundleID = bundleID
        self.start = start
        self.monitor = monitor
        self.screenshot = screenshot
    }

    /// A row without a tick is in none of the lists.
    public var isSaved: Bool { start || monitor || screenshot }

    /// The apps that may be started in their order, then the ones that are only in the other lists.
    /// - Parameters:
    ///   - bundleID: finds the bundle ID for an entry of `apps`.
    ///   - name: finds the name for a bundle ID.
    public static func merge(apps: [String], monitored: [String], screenshot: [String] = [], bundleID: (String) -> String?, name: (String) -> String?) -> [AppEntry] {
        var result = apps.map { AppEntry(name: $0, bundleID: bundleID($0), start: true, monitor: false) }
        for (id, tick) in monitored.map({ ($0, \AppEntry.monitor) }) + screenshot.map({ ($0, \AppEntry.screenshot) }) {
            let name = name(id)
            // An entry that is not in one of the usual folders is only known by its name.
            if let index = result.firstIndex(where: { $0.bundleID.map { $0.isSame(as: id) } ?? $0.name.isSame(as: name ?? id) }) {
                result[index].bundleID = id
                result[index][keyPath: tick] = true
            } else {
                var entry = AppEntry(name: name ?? id, bundleID: id, start: false, monitor: false)
                entry[keyPath: tick] = true
                result.append(entry)
            }
        }
        return result
    }

    /// Whether both rows stand for the same app.
    public func isSameApp(as other: AppEntry) -> Bool {
        if let bundleID, let otherID = other.bundleID { return bundleID.isSame(as: otherID) }
        return name.isSame(as: other.name)
    }
}

extension Array where Element == AppEntry {
    /// For `apps` in mac2mqtt.yaml.
    public var startable: [String] { filter(\.start).map(\.name) }
    /// For `appMonitor` in mac2mqtt.yaml.
    public var monitored: [String] { filter(\.monitor).compactMap(\.bundleID) }
    /// For `screenshot.apps` in mac2mqtt.yaml.
    public var pictured: [String] { filter(\.screenshot).compactMap(\.bundleID) }
}

private extension String {
    func isSame(as other: String) -> Bool { caseInsensitiveCompare(other) == .orderedSame }
}
