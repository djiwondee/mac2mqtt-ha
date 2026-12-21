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

    public static let current = AppIdentity(name: "Mac2MQTT-HA", bundleID: "io.github.djiwondee.mac2mqtt-ha",
                                            serviceLabel: "io.github.djiwondee.mac2mqtt-ha.daemon", logName: "mac2mqtt-ha.log")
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
