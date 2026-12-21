import Foundation

/// Inhalt von mac2mqtt.yaml. Dienst und App teilen sich diese Definition, damit die App beim
/// Speichern keine Einträge verliert, die sie selbst nicht anzeigt.
public struct AppConfig: Codable, Equatable, Sendable {
    public struct MQTT: Codable, Equatable, Sendable {
        public var host: String
        public var port: Int
        public var username: String?
        public var password: String?
        public var useTLS: Bool
        public var keepAliveSeconds: UInt16

        public init(host: String, port: Int, username: String?, password: String?, useTLS: Bool, keepAliveSeconds: UInt16) {
            self.host = host
            self.port = port
            self.username = username
            self.password = password
            self.useTLS = useTLS
            self.keepAliveSeconds = keepAliveSeconds
        }
    }

    public struct Topics: Codable, Equatable, Sendable {
        public var base: String

        public init(base: String) { self.base = base }
    }

    public struct HomeAssistant: Codable, Equatable, Sendable {
        public var discovery: Bool?
        public var discoveryPrefix: String?
        public var suggestedArea: String?
        /// „de“ oder „en“; ohne Angabe gilt die Sprache des Macs.
        public var language: String?

        public init(discovery: Bool? = nil, discoveryPrefix: String? = nil, suggestedArea: String? = nil, language: String? = nil) {
            self.discovery = discovery
            self.discoveryPrefix = discoveryPrefix
            self.suggestedArea = suggestedArea
            self.language = language
        }
    }

    public struct Camera: Codable, Equatable, Sendable {
        /// Einzelbilder per MQTT erlauben. Ohne Angabe nein: Die Kamera soll niemand unbemerkt freigeben.
        public var snapshots: Bool?

        public init(snapshots: Bool? = nil) { self.snapshots = snapshots }
    }

    public var computerName: String
    public var mqtt: MQTT
    public var topics: Topics
    public var homeAssistant: HomeAssistant?
    /// Apps, die per MQTT gestartet werden dürfen (Name, Bundle-ID oder Pfad). Leer = keine.
    public var apps: [String]?
    public var camera: Camera?

    public init(computerName: String, mqtt: MQTT, topics: Topics,
                homeAssistant: HomeAssistant? = nil, apps: [String]? = nil, camera: Camera? = nil) {
        self.computerName = computerName
        self.mqtt = mqtt
        self.topics = topics
        self.homeAssistant = homeAssistant
        self.apps = apps
        self.camera = camera
    }

    public var baseTopic: String { "\(topics.base)/\(computerName)" }

    /// Eine Zeile für das Protokoll beim Start des Dienstes, damit sich Änderungen nachvollziehen
    /// lassen. Ohne Passwort; nur ob eines vorhanden ist.
    public func logSummary(hasPassword: Bool) -> String {
        let user = (mqtt.username ?? "").isEmpty ? "none" : mqtt.username!
        let area = homeAssistant?.suggestedArea.flatMap { $0.isEmpty ? nil : $0 } ?? "none"
        let appList = apps ?? []
        return "Settings: broker \(mqtt.host):\(mqtt.port), TLS \(mqtt.useTLS ? "on" : "off"), "
            + "user \(user), password \(hasPassword ? "set" : "none"), topics \(baseTopic), "
            + "discovery \(discoveryEnabled ? "on (\(discoveryPrefix))" : "off"), language \(language.rawValue), "
            + "area \(area), camera \(snapshotsEnabled ? "on" : "off"), "
            + "apps \(appList.isEmpty ? "none" : appList.joined(separator: ", "))"
    }
    public var discoveryEnabled: Bool { homeAssistant?.discovery ?? true }
    public var snapshotsEnabled: Bool { camera?.snapshots ?? false }
    public var discoveryPrefix: String {
        let prefix = homeAssistant?.discoveryPrefix ?? ""
        return prefix.isEmpty ? "homeassistant" : prefix
    }

    public var language: Language {
        homeAssistant?.language.flatMap(Language.init(identifier:)) ?? .preferred()
    }

    /// Ohne Leereinträge und Doppelte; die Reihenfolge bleibt.
    public var allowedApps: [String] {
        var seen = Set<String>()
        return (apps ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }
}
