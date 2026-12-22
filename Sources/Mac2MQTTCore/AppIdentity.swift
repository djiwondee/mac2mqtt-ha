import Foundation

/// The names the app and the service use on the Mac. Deliberately different from the original's, so
/// that the two do not overwrite each other's service and settings.
/// build-app.sh writes the name and bundle ID into Info.plist.
public struct AppIdentity: Equatable, Sendable {
    public let name: String
    public let bundleID: String
    public let serviceLabel: String
    public let logName: String

    public init(name: String, bundleID: String, serviceLabel: String, logName: String) {
        self.name = name
        self.bundleID = bundleID
        self.serviceLabel = serviceLabel
        self.logName = logName
    }

    public static let current = AppIdentity(name: "Mac2MQTT-HA", bundleID: "io.github.djiwondee.mac2mqtt-ha",
                                            serviceLabel: "io.github.djiwondee.mac2mqtt-ha.daemon", logName: "mac2mqtt-ha.log")
    /// The program files in the app bundle (the technical names, lowercase like Unix daemons).
    public static let appExecutable = "mac2mqtt-ha"
    public static let serviceExecutable = "mac2mqtt-had"
    /// Names in the bundle up to 2.1. v2.1.1 keeps them as links, because the updater of 2.1 and
    /// earlier checks that they exist before it installs an update.
    public static let legacyAppExecutable = "mac2mqtt-ui"
    public static let legacyServiceExecutable = "mac2mqttd"

    /// Name up to 0.14, also the original's.
    public static let previous = AppIdentity(name: "Mac2MQTT", bundleID: "com.example.mac2mqtt-ui",
                                             serviceLabel: "com.example.mac2mqttd", logName: "mac2mqttd.log")

    /// Settings, service and lock file.
    public func supportDirectory(home: String = NSHomeDirectory()) -> String { "\(home)/Library/Application Support/\(name)" }
    public func launchAgentPath(home: String = NSHomeDirectory()) -> String { "\(home)/Library/LaunchAgents/\(serviceLabel).plist" }
    public func logPath(home: String = NSHomeDirectory()) -> String { "\(home)/Library/Logs/\(logName)" }
    /// The installed copy of the service. Without a Developer ID, macOS shows this file name in
    /// Login Items and Activity Monitor, so it is readable and differs from the app's.
    public var serviceFileName: String { "\(name) Service" }
    /// File names the installed service had before; removed once the service runs under its new name.
    public static let previousServiceFileNames = ["mac2mqttd", "Mac2MQTT-HA"]
    /// Entry in the keychain.
    public var keychainService: String { name }
}
