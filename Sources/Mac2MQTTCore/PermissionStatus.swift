import Foundation

/// The macOS permissions of the service, as the service itself sees them. macOS grants them per program,
/// so the app cannot ask for the service; the service writes them to a small file instead.
/// It is written only when something changes and read when the settings show the permissions.
public struct PermissionStatus: Codable, Equatable, Sendable {
    public enum State: String, Codable, Sendable {
        case allowed, denied, notAsked
    }

    /// nil: unknown, for example because the service has not checked yet.
    public var camera: State?
    public var accessibility: State?
    public var automation: State?
    public var localNetwork: State?

    public init(camera: State? = nil, accessibility: State? = nil, automation: State? = nil, localNetwork: State? = nil) {
        self.camera = camera
        self.accessibility = accessibility
        self.automation = automation
        self.localNetwork = localNetwork
    }

    public static let fileName = "permissions.json"
    /// The app posts it (distributed, without content) to have the service check again,
    /// for example after a permission was changed in System Settings.
    public static let refreshNotification = "\(AppIdentity.current.bundleID).refreshPermissions"

    public func write(toDirectory directory: String) throws {
        try JSONEncoder().encode(self).write(to: URL(fileURLWithPath: "\(directory)/\(Self.fileName)"), options: .atomic)
    }

    public static func read(fromDirectory directory: String) -> PermissionStatus? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: "\(directory)/\(fileName)")) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    /// Result of AEDeterminePermissionToAutomateTarget without asking: nil if it says nothing about the permission
    /// (for example when the target app is not running).
    public static func automation(osStatus: Int32) -> State? {
        switch osStatus {
        case 0: .allowed
        case -1743: .denied          // errAEEventNotPermitted
        case -1744: .notAsked        // errAEEventWouldRequireUserConsent
        default: nil
        }
    }
}

/// Decides how the service learns the camera permission. Its own process is never asked: macOS keeps giving a
/// running process the answer from before the user decided. A new helper process gets the current one.
public enum CameraPermissionCheck: Equatable, Sendable {
    public enum Event: Equatable, Sendable {
        case started
        /// The app shows the permissions and wants to know them again.
        case refresh
        /// The question to the user was answered, or a camera command ran.
        case used(succeeded: Bool)
    }

    /// Leave the last known state as it is.
    case keep
    /// Start the helper process, which only reads the state and never makes macOS ask.
    case askHelper
    case known(PermissionStatus.State)

    public init(after event: Event, cameraEnabled: Bool) {
        guard cameraEnabled else { self = .keep; return }
        switch event {
        case .started, .refresh: self = .askHelper
        case .used(succeeded: true): self = .known(.allowed)
        // The reason can be something else, for example no camera.
        case .used(succeeded: false): self = .askHelper
        }
    }

    /// The helper's answer; nil if it is not one, and the last known state stays.
    public static func state(helperOutput: Data) -> PermissionStatus.State? {
        PermissionStatus.State(rawValue: String(decoding: helperOutput, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

extension IPAddress {
    /// True for addresses that macOS counts as the local network: private IPv4 ranges, link-local and
    /// unique-local IPv6. Loopback is not included; it needs no permission.
    public static func isLocalNetwork(_ text: String) -> Bool {
        guard let address = normalized(text) else { return false }
        if address.contains(":") {
            let lower = address.lowercased()
            return lower.hasPrefix("fe80:") || lower.hasPrefix("fc") || lower.hasPrefix("fd")
        }
        let parts = address.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4 else { return false }
        switch (parts[0], parts[1]) {
        case (10, _), (192, 168), (169, 254): return true
        case (172, let second): return (16...31).contains(second)
        default: return false
        }
    }
}
