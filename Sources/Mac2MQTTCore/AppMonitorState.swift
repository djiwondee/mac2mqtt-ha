import Foundation

/// An app whose state Home Assistant may see.
public struct MonitoredApp: Equatable, Sendable {
    public let bundleID: String
    public let name: String

    public init(bundleID: String, name: String) {
        self.bundleID = bundleID
        self.name = name
    }

    public static let keyPrefix = "app_running_"

    /// Key of the entity and last part of its status topic. It follows the bundle ID, so it survives
    /// a renamed app and another language. Home Assistant allows only [a-zA-Z0-9_-].
    public var key: String {
        Self.keyPrefix + String(bundleID.lowercased().map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") ? $0 : "_" })
    }
}

/// Turns what macOS says about running apps into the states for Home Assistant. Apps that are not
/// monitored never appear in the result by name or bundle ID.
public struct AppMonitorState: Equatable, Sendable {
    public static let activeAppKey = "active_app"

    private let apps: [MonitoredApp]
    private let other: String
    private var running: Set<String> = []
    private var active: String?

    public init(apps: [MonitoredApp], language: Language) {
        self.apps = apps
        other = language.otherApp
    }

    /// - Parameter bundleIDs: one entry per running process. An app with several instances stays
    ///   running until the last one has quit.
    public mutating func setRunning(_ bundleIDs: some Sequence<String>) {
        running = Set(bundleIDs.lazy.map { $0.lowercased() })
            .intersection(apps.map { $0.bundleID.lowercased() })
    }

    /// - Parameter bundleID: the app in front, nil if there is none or it has no bundle ID.
    public mutating func setActive(_ bundleID: String?) {
        active = bundleID.flatMap { id in apps.first { $0.bundleID.caseInsensitiveCompare(id) == .orderedSame }?.name }
    }

    /// Status topic to value, for all monitored apps. Empty if none is monitored.
    public var statuses: [String: String] {
        guard !apps.isEmpty else { return [:] }
        var result = [Self.activeAppKey: active ?? other]
        for app in apps { result[app.key] = String(running.contains(app.bundleID.lowercased())) }
        return result
    }
}

extension Language {
    /// State of "Active app" while an app that is not monitored is in front.
    public var otherApp: String { self == .german ? "Andere" : "Other" }
}
