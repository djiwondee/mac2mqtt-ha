import Foundation

/// Unter welchem Namen App und Dienst auf dem Mac auftreten. Bewusst andere Namen als beim Original,
/// damit sich beide nicht gegenseitig Dienst und Einstellungen überschreiben.
/// build-app.sh trägt Name und Bundle-ID in die Info.plist ein.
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

    public static let release = AppIdentity(name: "Mac2MQTT-HA", bundleID: "io.github.djiwondee.mac2mqtt-ha",
                                            serviceLabel: "io.github.djiwondee.mac2mqtt-ha.daemon", logName: "mac2mqtt-ha.log")
    /// Local builds (build-app.sh outside GitHub Actions): installs next to a release with its own settings,
    /// service, log, keychain entry, MQTT topics and Home Assistant device.
    public static let beta = AppIdentity(name: "Mac2MQTT-HA-Beta", bundleID: "io.github.djiwondee.mac2mqtt-ha-beta",
                                         serviceLabel: "io.github.djiwondee.mac2mqtt-ha-beta.daemon", logName: "mac2mqtt-ha-beta.log")
#if MAC2MQTT_BETA
    public static let current = beta
#else
    public static let current = release
#endif

    public var isBeta: Bool { self == .beta }
    /// Added to the MQTT topics and to the device ID, so that a beta never answers the release's commands.
    public var instanceSuffix: String { isBeta ? "-beta" : "" }
    /// Name bis 0.14, zugleich der des Originals.
    public static let previous = AppIdentity(name: "Mac2MQTT", bundleID: "com.example.mac2mqtt-ui",
                                             serviceLabel: "com.example.mac2mqttd", logName: "mac2mqttd.log")

    /// Einstellungen, Dienst und Sperrdatei.
    public func supportDirectory(home: String = NSHomeDirectory()) -> String { "\(home)/Library/Application Support/\(name)" }
    public func launchAgentPath(home: String = NSHomeDirectory()) -> String { "\(home)/Library/LaunchAgents/\(serviceLabel).plist" }
    public func logPath(home: String = NSHomeDirectory()) -> String { "\(home)/Library/Logs/\(logName)" }
    /// Eintrag im Schlüsselbund.
    public var keychainService: String { name }
}
