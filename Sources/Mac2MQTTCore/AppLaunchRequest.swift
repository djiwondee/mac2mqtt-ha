import Foundation

/// An entry of `apps` in mac2mqtt.yaml: path, bundle ID or name.
public enum AppLaunchRequest: Equatable, Sendable {
    case path(String)
    case bundleID(String)
    case name(String)

    public init(entry: String) {
        if entry.hasPrefix("/") {
            self = .path(entry)
        } else if entry.contains("."), !entry.contains(" ") {
            self = .bundleID(entry)   // or a name with a dot, such as "draw.io"
        } else {
            self = .name(entry)
        }
    }

    /// Whether a running app is the one that is meant. Only apps count, never a bare program that
    /// happens to have the same name.
    public func matches(bundleID: String?, name: String?, url: URL?) -> Bool {
        guard let url, url.pathExtension.lowercased() == "app" else { return false }
        func isSame(_ first: String?, _ second: String) -> Bool { first?.caseInsensitiveCompare(second) == .orderedSame }
        // The name of a running app is translated ("Kalender"), the list usually has the file name ("Calendar").
        func hasName(_ wanted: String) -> Bool { isSame(name, wanted) || isSame(url.deletingPathExtension().lastPathComponent, wanted) }
        switch self {
        case .path(let path): return url.resolvingSymlinksInPath().path == URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        case .bundleID(let wanted): return isSame(bundleID, wanted) || hasName(wanted)
        case .name(let wanted): return hasName(wanted)
        }
    }
}
