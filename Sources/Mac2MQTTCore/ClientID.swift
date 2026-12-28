import CryptoKit
import Foundation

/// The name the service signs in to the broker with. Always the same on one Mac, so that the MQTT library
/// does not leave a new file in ~/Library/Preferences at every start, and the broker replaces a dead
/// connection at once instead of waiting for its timeout.
public enum ClientID {
    /// - Parameters:
    ///   - device: The hardware ID, not the computer name: the broker disconnects one of two clients with the same ID.
    ///   - user: Two people can run the service on one Mac.
    ///   - service: Keeps a test copy apart from the installed service.
    /// - Returns: 23 letters and digits, which every broker has to accept (MQTT 3.1.1, 3.1.3.1).
    public static func make(device: String, user: UInt32, service: String) -> String {
        let hash = SHA256.hash(data: Data("\(device)|\(user)|\(service)".utf8)).map { String(format: "%02x", $0) }.joined()
        return "mac2mqtt" + hash.prefix(15)
    }
}

/// Up to v2.7.0-beta.2 every start used a new random ID, and CocoaMQTT left an empty settings file for each.
public enum OldClientFiles {
    static let prefix = "cocomqtt-mac2mqtt-had-"

    /// Only our own random IDs: other programs use the same library, and the original app and our versions up
    /// to 2.1 share the name `mac2mqttd`, so those files stay.
    public static func domains(in fileNames: [String]) -> [String] {
        fileNames.filter { $0.range(of: "^\(prefix).+-[0-9A-F]{8}\\.plist$", options: .regularExpression) != nil }
            .map { String($0.dropLast(".plist".count)) }
    }

    /// Whether the settings file has no entries. Anything unreadable counts as not empty.
    public static func isEmpty(_ data: Data) -> Bool {
        (try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])?.isEmpty == true
    }
}
