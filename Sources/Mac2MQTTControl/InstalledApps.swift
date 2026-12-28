import AppKit
import Mac2MQTTCore

/// Finds apps on this Mac by what mac2mqtt.yaml holds: name, bundle ID or path.
enum InstalledApps {
    static func url(for entry: String) -> URL? {
        if entry.hasPrefix("/") { return FileManager.default.fileExists(atPath: entry) ? URL(fileURLWithPath: entry) : nil }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: entry) { return url }
        let folders = ["/Applications", "/Applications/Utilities", "/System/Applications",
                       "/System/Applications/Utilities", "\(NSHomeDirectory())/Applications"]
        // In /Applications, Safari is only a link; its icon would get an arrow.
        return folders.map { "\($0)/\(entry).app" }.first { FileManager.default.fileExists(atPath: $0) }
            .map { URL(fileURLWithPath: $0).resolvingSymlinksInPath() }
    }

    static func bundleID(for entry: String) -> String? { url(for: entry).flatMap(Bundle.init(url:))?.bundleIdentifier }

    /// The name that starts the app and that Home Assistant shows in its selection.
    static func name(of url: URL) -> String { url.deletingPathExtension().lastPathComponent }
    static func name(bundleID: String) -> String? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map(name(of:))
    }

    /// The name of the entity in Home Assistant, the same as in the service.
    static func entityName(bundleID: String, language: Language) -> String {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map { AppName.localized(app: $0, language: language) } ?? bundleID
    }

    /// The general app icon if the app was not found.
    static func icon(for entry: String) -> NSImage {
        url(for: entry).map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSWorkspace.shared.icon(for: .application)
    }
}
